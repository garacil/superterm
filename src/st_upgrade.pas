unit st_upgrade;

{$mode objfpc}{$H+}

// GNU/Linux only. A handoff is a private, sealed, anonymous file. It travels
// across exec in the server itself, never through the control socket. Only
// descriptors explicitly named by the snapshot may survive the exec.
interface

uses Classes, SysUtils, BaseUnix, Unix;

const
  UPGRADE_FORMAT = 1;
  UPGRADE_CHECK = '--st-check-upgrade';
  UPGRADE_RESUME = '--st-resume-upgrade';
  UPGRADE_ROLLBACK = '--st-rollback-upgrade';
  UPGRADE_CHECK_OK = 73;

type
  EUpgrade = class(Exception);
  TUpgradeStream = class(THandleStream)
  private
    FFds: array of cint;
    FWritten: Int64;
    procedure RegisterFd(Fd: cint);
  public
    function Write(const Buffer; Count: Longint): Longint; override;
    procedure PutInt(Value: Longint);
    function GetInt: Longint;
    function Bounded(LowValue, HighValue: Longint): Longint;
    procedure PutBytes(const Value: RawByteString);
    function GetBytes: RawByteString;
    procedure PutFd(Fd: cint);
    function GetFd: cint;
    procedure SetInheritable(Enable: boolean);
    procedure Seal;
    procedure CheckSealed;
    procedure TryUpgrade(Image: cint; const Name: string);
  end;

function NewCheckpoint: cint;
function ImageId(Fd: cint): string;
function OpenImage(const Path: string): cint;
function SelfImageId: string;
procedure ExecuteImage(Image, State: cint; const Name, Mode: string);
procedure RequireUpgrade(Ok: boolean; const Reason: string);

implementation

const
  // Linux UAPI, linux/memfd.h and linux/fcntl.h
  MFD_ALLOW_SEALING = 2;
  F_ADD_SEALS = 1033;
  F_GET_SEALS = 1034;
  REQUIRED_SEALS = 15; // SEAL | SHRINK | GROW | WRITE
  MAX_CHECKPOINT = 512 * 1024 * 1024;
  MAX_FIELD = 16 * 1024 * 1024;
  CHECK_TIMEOUT_MS = 10000;

function memfd_create(Name: PAnsiChar; Flags: cardinal): cint;
  cdecl; external 'c' name 'memfd_create';

procedure RequireUpgrade(Ok: boolean; const Reason: string);
begin
  if not Ok then raise EUpgrade.Create(Reason);
end;

function NewCheckpoint: cint;
begin
  Result := memfd_create('superterm-upgrade', MFD_ALLOW_SEALING);
  RequireUpgrade(Result >= 0, 'checkpoint');
end;

function OpenImage(const Path: string): cint;
var
  St: Stat;
begin
  // The daemon supplies its original, resolved executable path. The caller
  // cannot nominate an executable. Pin its inode across both exec calls.
  Result := FpOpen(PAnsiChar(Path), O_RDONLY or O_NONBLOCK, 0);
  St := Default(Stat);
  if (Result < 0) or (FpFStat(Result, St) <> 0) or
     not FpS_ISREG(St.st_mode) or ((St.st_mode and &6022) <> 0) or
     ((St.st_uid <> 0) and (St.st_uid <> FpGetEUid)) then
  begin
    if Result >= 0 then FpClose(Result);
    raise EUpgrade.Create('image');
  end;
end;

function ImageId(Fd: cint): string;
var
  St: Stat;
begin
  St := Default(Stat);
  RequireUpgrade(FpFStat(Fd, St) = 0, 'image');
  Result := IntToStr(QWord(St.st_dev)) + '/' + IntToStr(QWord(St.st_ino));
end;

function SelfImageId: string;
var
  Fd: cint;
begin
  Fd := OpenImage('/proc/self/exe');
  try
    Result := ImageId(Fd);
  finally
    FpClose(Fd);
  end;
end;

function TUpgradeStream.Write(const Buffer; Count: Longint): Longint;
begin
  RequireUpgrade((Count >= 0) and (FWritten + Count <= MAX_CHECKPOINT), 'size');
  Result := inherited Write(Buffer, Count);
  Inc(FWritten, Result);
end;

procedure TUpgradeStream.PutInt(Value: Longint);
begin
  WriteBuffer(Value, SizeOf(Value));
end;

function TUpgradeStream.GetInt: Longint;
begin
  Result := 0;
  ReadBuffer(Result, SizeOf(Result));
end;

function TUpgradeStream.Bounded(LowValue, HighValue: Longint): Longint;
begin
  Result := GetInt;
  RequireUpgrade((Result >= LowValue) and (Result <= HighValue), 'format');
end;

procedure TUpgradeStream.PutBytes(const Value: RawByteString);
begin
  RequireUpgrade(Length(Value) <= MAX_FIELD, 'size');
  PutInt(Length(Value));
  if Value <> '' then WriteBuffer(Value[1], Length(Value));
end;

function TUpgradeStream.GetBytes: RawByteString;
var
  N: Longint;
begin
  Result := '';
  N := Bounded(0, MAX_FIELD);
  RequireUpgrade(N <= Size - Position, 'format');
  SetLength(Result, N);
  if N <> 0 then ReadBuffer(Result[1], N);
end;

procedure TUpgradeStream.RegisterFd(Fd: cint);
var
  I: integer;
begin
  RequireUpgrade((Fd > 2) and (Fd <> Handle) and
    (FpFcntl(Fd, F_GETFD, 0) >= 0), 'descriptor');
  for I := 0 to High(FFds) do
    RequireUpgrade(FFds[I] <> Fd, 'descriptor');
  SetLength(FFds, Length(FFds) + 1);
  FFds[High(FFds)] := Fd;
end;

procedure TUpgradeStream.PutFd(Fd: cint);
begin
  RegisterFd(Fd);
  RequireUpgrade((FpFcntl(Fd, F_GETFD, 0) and 1) = 1, 'descriptor');
  PutInt(Fd);
end;

function TUpgradeStream.GetFd: cint;
begin
  Result := GetInt;
  RegisterFd(Result);
end;

procedure TUpgradeStream.SetInheritable(Enable: boolean);
var
  I: integer;
  Ok: boolean;
begin
  Ok := True;
  for I := 0 to High(FFds) do
    if FpFcntl(FFds[I], F_SETFD, Ord(not Enable)) <> 0 then Ok := False;
  RequireUpgrade(Ok, 'descriptor');
end;

procedure TUpgradeStream.Seal;
begin
  RequireUpgrade((Size = FWritten) and
    (FpFcntl(Handle, F_ADD_SEALS, REQUIRED_SEALS) = 0), 'checkpoint');
end;

procedure TUpgradeStream.CheckSealed;
var
  Flags: cint;
begin
  Flags := FpFcntl(Handle, F_GET_SEALS, 0);
  RequireUpgrade((Handle > 2) and (Flags >= 0) and
    ((Flags and REQUIRED_SEALS) = REQUIRED_SEALS) and
    (Size > 0) and (Size <= MAX_CHECKPOINT), 'checkpoint');
  Position := 0;
end;

procedure ExecuteImage(Image, State: cint; const Name, Mode: string);
var
  Path, StateArg: string;
  Args: array[0..3] of PAnsiChar;
begin
  Path := '/proc/self/fd/' + IntToStr(Image);
  StateArg := IntToStr(State);
  Args[0] := PAnsiChar(Name);
  Args[1] := PAnsiChar(Mode);
  Args[2] := PAnsiChar(StateArg);
  Args[3] := nil;
  FpExecve(PAnsiChar(Path), @Args[0], System.envp);
end;

procedure TUpgradeStream.TryUpgrade(Image: cint; const Name: string);
var
  Child, R: TPid;
  Status: cint;
  Start: QWord;
begin
  Seal;
  Position := 0;
  try
    SetInheritable(True);
    // All pane workers have joined. The child can validate the complete
    // restore but must never adopt, read from or tear down any live pane.
    Child := FpFork;
    if Child = 0 then
    begin
      ExecuteImage(Image, Handle, Name, UPGRADE_CHECK);
      FpExit(127);
    end;
    RequireUpgrade(Child > 0, 'check');
    Start := GetTickCount64;
    Status := 0;
    repeat
      R := FpWaitPid(Child, Status, WNOHANG);
      if R = Child then Break;
      if (R < 0) and (FpGetErrNo <> ESysEINTR) then
        raise EUpgrade.Create('check');
      if GetTickCount64 - Start >= CHECK_TIMEOUT_MS then
      begin
        // Still our own unreaped probe. Never signal a group or the daemon.
        FpKill(Child, SIGKILL);
        repeat
          R := FpWaitPid(Child, Status, 0);
        until (R >= 0) or (FpGetErrNo <> ESysEINTR);
        raise EUpgrade.Create('timeout');
      end;
      Sleep(5);
    until False;
    // A program exiting with the same status by accident is not a probe.
    // The shared file offset must show an exact, complete restore too.
    RequireUpgrade((Status = UPGRADE_CHECK_OK shl 8) and (Position = FWritten),
      'check');
    ExecuteImage(Image, Handle, Name, UPGRADE_RESUME);
    raise EUpgrade.Create('exec');
  finally
    // Reached only on refusal or failed exec. Re-arm close-on-exec before
    // the old reactor can spawn even one new shell.
    SetInheritable(False);
  end;
end;

end.
