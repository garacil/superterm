// Private daemon checkpoint. Bump UPGRADE_FORMAT whenever this layout or
// the full TScreen stream changes incompatibly. No Pascal object, pointer,
// lock, worker or launch template is copied between program images.
function UpgradeRequest(const Id, Image: string): RawByteString;
begin
  Result := IntToStr(UPGRADE_FORMAT) + ':' + Id + ':' + Image;
end;

function UpgradeSession(const Info: TSessionInfo; out Reply: string): boolean;
var
  Payload: TByteArray;
  Request: RawByteString;
  Attempt: integer;
begin
  Result := False;
  Reply := 'unsupported';
  if (Info.UpgradeFormat <> UPGRADE_FORMAT) or (Info.Id = '') then Exit;
  try
    Request := UpgradeRequest(Info.Id, SelfImageId);
  except
    on EUpgrade do
    begin
      Reply := 'image';
      Exit;
    end;
  end;
  Payload := nil;
  SetLength(Payload, Length(Request));
  Move(Request[1], Payload[0], Length(Request));
  // Session discovery and concurrent list/capture requests can briefly
  // occupy another control slot. Only an explicit refusal is retryable.
  // Never replay a request whose final acknowledgement may have been lost.
  for Attempt := 0 to 4 do
  begin
    if Attempt > 0 then Sleep(17 * Attempt);
    Result := CtlSimple(Info.SocketPath, FRAME_CTL_UPGRADE, -1, Payload, Reply);
    if Result or (Reply <> 'busy') then Exit;
  end;
end;

// The profile layout stores ratios rounded to thousandths. Keep the exact
// floating-point split positions as well, even after repeated upgrades.
procedure UpgradeRatios(S: TUpgradeStream; Node: TNode; Loading: boolean);
begin
  if (Node = nil) or not Node.IsSplit then Exit;
  if Loading then S.ReadBuffer(Node.Ratio, SizeOf(Node.Ratio))
  else S.WriteBuffer(Node.Ratio, SizeOf(Node.Ratio));
  RequireUpgrade((Node.Ratio > 0) and (Node.Ratio < 1), 'format');
  UpgradeRatios(S, Node.A, Loading);
  UpgradeRatios(S, Node.B, Loading);
end;

procedure SaveTabUpgrade(S: TUpgradeStream; Tab: TTabState);
var
  I: integer;
begin
  S.PutBytes(Tab.TabName);
  S.PutInt(Tab.FDeskW);
  S.PutInt(Tab.FDeskH);
  S.PutInt(Tab.FPaneCount);
  S.PutInt(Tab.FFocused);
  S.PutInt(Ord(Tab.FGeomValid));
  S.PutBytes(SaveLayoutString(Tab.FLayout));
  UpgradeRatios(S, Tab.FLayout.Root, False);
  for I := 0 to Tab.FPaneCount - 1 do
  begin
    S.PutBytes(Tab.FTitles[I]);
    S.PutInt(Ord(Tab.FTitleFixed[I]));
    S.PutBytes(Tab.FTerms[I]);
    S.WriteBuffer(Tab.FGeom[I], SizeOf(TPaneGeom));
    Tab.FPanes[I].SaveUpgrade(S);
    Tab.FScreens[I].SaveToStream(S);
  end;
end;

procedure LoadTabUpgrade(S: TUpgradeStream; Tab: TTabState);
var
  I: integer;
begin
  Tab.TabName := S.GetBytes;
  Tab.FDeskW := S.Bounded(DESKTOP_MIN_W, DESKTOP_MAX_W);
  Tab.FDeskH := S.Bounded(DESKTOP_MIN_H, DESKTOP_MAX_H);
  Tab.FPaneCount := S.Bounded(0, MAX_PANES);
  Tab.FFocused := S.Bounded(-1, Tab.FPaneCount - 1);
  Tab.FGeomValid := S.Bounded(0, 1) <> 0;
  RequireUpgrade(LoadLayoutString(S.GetBytes, Tab.FLayout, True) and
    (Tab.FLayout.PaneCount = Tab.FPaneCount), 'layout');
  Tab.FLayout.Focused := Tab.FFocused;
  UpgradeRatios(S, Tab.FLayout.Root, True);
  for I := 0 to Tab.FPaneCount - 1 do
  begin
    Tab.FTitles[I] := S.GetBytes;
    Tab.FTitleFixed[I] := S.Bounded(0, 1) <> 0;
    Tab.FTerms[I] := S.GetBytes;
    S.ReadBuffer(Tab.FGeom[I], SizeOf(TPaneGeom));
    Tab.FPanes[I] := TPty.Create;
    Tab.FPanes[I].LoadUpgrade(S);
    Tab.FScreens[I] := TScreen.Create(1, 1, 0);
    RequireUpgrade(Tab.FScreens[I].LoadFromStream(S), 'screen');
  end;
end;

procedure WriteTabConnections(S: TUpgradeStream; Tab: TTabState);
var
  I: integer;
begin
  for I := 0 to Tab.FPaneCount - 1 do
  begin
    S.PutBytes(Tab.FPanes[I].ProfileCmd);
    S.PutBytes(Tab.FPanes[I].ProfileConnect);
    S.PutBytes(Tab.FPanes[I].ProfilePostConnect);
  end;
end;

procedure ReadTabConnections(S: TUpgradeStream; Tab: TTabState);
var
  I: integer;
begin
  for I := 0 to Tab.FPaneCount - 1 do
  begin
    Tab.FPanes[I].ProfileCmd := S.GetBytes;
    Tab.FPanes[I].ProfileConnect := S.GetBytes;
    Tab.FPanes[I].ProfilePostConnect := S.GetBytes;
  end;
end;

procedure TDetachedSession.SaveUpgrade(S: TUpgradeStream; Reply: cint);
var
  I: integer;
begin
  // A transfer can only capture a settled reactor. Refuse rather than
  // omit any output that has not yet reached the client buffers.
  RequireUpgrade((FWorkerCount = 0) and (FWorkerResultCount = 0), 'busy');
  S.PutBytes(FName);
  S.PutBytes(FProfile);
  S.PutBytes(FCreated);
  S.PutBytes(PaneSessionId);
  S.PutFd(FListener);
  S.PutFd(Reply);
  S.WriteQWord(FSocketDev);
  S.WriteQWord(FSocketIno);
  S.WriteQWord(FRevision);
  S.WriteQWord(FNextCommandSequence);
  S.WriteQWord(FNextConnectionGeneration);
  S.WriteQWord(FEmptySince);
  S.PutInt(FRetiredChildCount);
  for I := 0 to FRetiredChildCount - 1 do S.PutInt(FRetiredChildren[I]);
  S.PutInt(Length(FTabs));
  S.PutInt(FActiveTab);
  for I := 0 to High(FTabs) do SaveTabUpgrade(S, FTabs[I]);
  // Socket receive queues remain in the kernel. Retain the portions that
  // have already crossed into user space, including incomplete frames.
  for I := 0 to High(FClients) do
    with FClients[I] do
    begin
      S.PutInt(Ord(Fd >= 0));
      if Fd < 0 then Continue;
      S.PutFd(Fd);
      S.WriteQWord(Generation);
      S.PutInt(Caps);
      S.PutInt(HostW);
      S.PutInt(HostH);
      S.PutInt(Ord(Legacy));
      S.PutBytes(Chain);
      S.PutBytes(Copy(InBuf, InPos + 1, MaxInt));
      S.PutBytes(Copy(OutBuf, OutPos + 1, MaxInt));
    end;
  // Optional tail for profiles saved after a live upgrade. Older images
  // that cannot read it reject the rehearsal at their exact EOF check.
  for I := 0 to High(FTabs) do WriteTabConnections(S, FTabs[I]);
end;

procedure TDetachedSession.LoadUpgrade(S: TUpgradeStream);
var
  I: integer;
begin
  FCreated := S.GetBytes;
  RestorePaneSessionId(S.GetBytes);
  FListener := S.GetFd;
  FResumeReply := S.GetFd;
  FSocketDev := S.ReadQWord;
  FSocketIno := S.ReadQWord;
  FSocketIdentityValid := True;
  RequireUpgrade(OwnsSocketPath, 'identity');
  FRevision := S.ReadQWord;
  FNextCommandSequence := S.ReadQWord;
  FNextConnectionGeneration := S.ReadQWord;
  FEmptySince := S.ReadQWord;
  FRetiredChildCount := S.Bounded(0, Length(FRetiredChildren));
  for I := 0 to FRetiredChildCount - 1 do
    FRetiredChildren[I] := S.Bounded(1, High(TPid));
  SetLength(FTabs, S.Bounded(1, MAX_TABS));
  FActiveTab := S.Bounded(0, High(FTabs));
  for I := 0 to High(FTabs) do
  begin
    if I = FActiveTab then FTabs[I] := Self
    else FTabs[I] := TTabState.Create;
    LoadTabUpgrade(S, FTabs[I]);
  end;
  for I := 0 to High(FClients) do
    if S.Bounded(0, 1) <> 0 then
      with FClients[I] do
      begin
        Fd := S.GetFd;
        Generation := S.ReadQWord;
        Caps := S.GetInt;
        HostW := S.GetInt;
        HostH := S.GetInt;
        Legacy := S.Bounded(0, 1) <> 0;
        Chain := S.GetBytes;
        InBuf := S.GetBytes;
        OutBuf := S.GetBytes;
        LastProgress := GetTickCount64;
        Ready := True;
      end;
  if S.Position < S.Size then
    for I := 0 to High(FTabs) do ReadTabConnections(S, FTabs[I]);
  RequireUpgrade(S.Position = S.Size, 'format');
end;

procedure TDetachedSession.Upgrade(AIdx: integer; const Data: TByteArray);
var
  I, Reply, Candidate, Original, State: cint;
  S: TUpgradeStream;
  Expected: RawByteString;
begin
  Reply := FPending[AIdx].Fd;
  Candidate := -1;
  Original := -1;
  State := -1;
  S := nil;
  try
    try
      RequireUpgrade((FExecutable <> '') and (FPidIdentity <> '') and
        OwnsSocketPath, 'identity');
      Candidate := OpenImage(FExecutable);
      RequireUpgrade(FpFcntl(Candidate, F_SETFD, 1) = 0, 'descriptor');
      Expected := UpgradeRequest(PaneSessionId, ImageId(Candidate));
      RequireUpgrade((Length(Data) = Length(Expected)) and
        CompareMem(@Data[0], @Expected[1], Length(Expected)), 'image');
      Original := OpenImage('/proc/self/exe');
      if ImageId(Candidate) = ImageId(Original) then
      begin
        CtlReplyOk(Reply, SUPERTERM_VERSION);
        Exit;
      end;
      // Do not discard any other outstanding request, lease, transition or
      // deferred history. The caller can retry once the reactor is settled.
      RequireUpgrade(not FStop and (FCommandCount = 0) and
        (FLayoutTreeOwner < 0), 'busy');
      for I := 0 to High(FPending) do
        RequireUpgrade((I = AIdx) or (FPending[I].Fd < 0), 'busy');
      for I := 0 to High(FPaneLayoutOwner) do
        RequireUpgrade((FPaneLayoutOwner[I] < 0) and
          not FLayoutPreviews[I].Active, 'busy');
      for I := 0 to High(FClients) do
        with FClients[I] do
          RequireUpgrade((Fd < 0) or (Ready and (TabPending = 0) and
            (HistorySources = 0) and (SnapshotPending = 0) and
            not PeerClosed and not CloseQueued and not TerminalQueued), 'busy');
      State := NewCheckpoint;
      S := TUpgradeStream.Create(State);
      StopPaneWorkers;
      try
        // StopPaneWorkers uses bounded batches while joining the workers.
        // Once they have all joined, publish every remaining result before
        // discarding the old queue; the checkpoint carries the client output
        // buffers, not worker-result objects.
        while FWorkerResultCount > 0 do DrainWorkerResults;
        S.PutBytes('SuperTerm');
        S.PutInt(UPGRADE_FORMAT);
        S.PutInt(OsGetPid);
        S.PutBytes(FPidIdentity);
        S.PutInt(Original);
        S.PutBytes(ImageId(Original));
        S.PutBytes(ImageId(Candidate));
        S.PutBytes(FExecutable);
        S.PutInt(ATTACH_PROTO_VER);
        S.PutInt(SizeOf(TPaneGeom));
        S.PutInt(SizeOf(TCell));
        SaveUpgrade(S, Reply);
        S.TryUpgrade(Candidate, FExecutable);
      finally
        StartPaneWorkers;
      end;
    finally
      S.Free;
      if State >= 0 then FpClose(State);
      if Original >= 0 then FpClose(Original);
      if Candidate >= 0 then FpClose(Candidate);
    end;
  except
    on E: EUpgrade do CtlReplyErr(Reply, E.Message);
    on Exception do CtlReplyErr(Reply, 'checkpoint');
  end;
end;

procedure ResumeServerUpgrade;
var
  Mode, Name, Profile, Identity, OriginalId, CandidateId, Path: string;
  Server: TDetachedSession;
  S: TUpgradeStream;
  State, Original, Owner, Ready: cint;
  Probe, Rollback, CanRollback: boolean;
begin
  Mode := ParamStr(1);
  Probe := Mode = UPGRADE_CHECK;
  Rollback := Mode = UPGRADE_ROLLBACK;
  if not (Probe or Rollback or (Mode = UPGRADE_RESUME)) then Exit;
  if (ParamCount <> 2) or not TryStrToInt(ParamStr(2), State) or
     (State <= 2) then FpExit(2);
  // No destructor may touch a pane, the socket path or metadata until every
  // descriptor and the entire checkpoint have been validated. A probe takes
  // the raw exit path even on success. Its parent remains the sole owner.
  CanRollback := False;
  Original := -1;
  Path := '';
  try
    S := TUpgradeStream.Create(State);
    S.CheckSealed;
    RequireUpgrade((S.GetBytes = 'SuperTerm') and
      (S.GetInt = UPGRADE_FORMAT), 'format');
    Owner := S.GetInt;
    Identity := S.GetBytes;
    RequireUpgrade(((Probe and (Owner = FpGetPPid)) or
      (not Probe and (Owner = OsGetPid))) and (Identity <> '') and
      (ProcBirthIdentity(Owner) = Identity), 'identity');
    Original := S.Bounded(3, High(cint));
    OriginalId := S.GetBytes;
    CandidateId := S.GetBytes;
    Path := S.GetBytes;
    RequireUpgrade((ImageId(Original) = OriginalId) and
      ((Rollback and (SelfImageId = OriginalId)) or
       (not Rollback and (SelfImageId = CandidateId))), 'identity');
    CanRollback := not (Probe or Rollback);
    RequireUpgrade((S.GetInt = ATTACH_PROTO_VER) and
      (S.GetInt = SizeOf(TPaneGeom)) and (S.GetInt = SizeOf(TCell)), 'format');
    Name := S.GetBytes;
    Profile := S.GetBytes;
    st_video.SuppressFlush := True;
    Server := TDetachedSession.Create(Name, Profile, nil, nil, nil, nil, nil,
      -1, nil, DEFAULT_DESKTOP_W, DEFAULT_DESKTOP_H, nil);
    Server.FExecutable := Path;
    Server.LoadUpgrade(S);
    {$ifdef SUPERTERM_TEST_BUILD}
    if not Rollback and ((Probe and SessionStartupTestStage('upgrade-check')) or
      (not Probe and SessionStartupTestStage('upgrade-resume'))) then
      raise EUpgrade.Create('injected');
    {$endif}
    if Probe then
    begin
      S.SetInheritable(False);
      FpExit(UPGRADE_CHECK_OK);
    end;
    DebugSetRole('daemon');
    S.SetInheritable(False);
  except
    // An unexpected failure after the successful rehearsal can still return
    // to the pinned original program. Never loop if that restore fails too.
    if CanRollback then ExecuteImage(Original, State, Path, UPGRADE_ROLLBACK);
    FpExit(1);
  end;
  S.Free;
  FpClose(State);
  FpClose(Original);
  Server.FResumeRollback := Rollback;
  Server.AdoptPanes;
  Ready := -1;
  try
    Server.Run(Ready);
  finally
    Server.Free;
  end;
  DetachedServerChildFinished := True;
  Halt(0);
end;
