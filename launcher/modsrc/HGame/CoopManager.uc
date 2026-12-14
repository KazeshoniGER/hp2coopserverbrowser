//================================================================================
// CoopManager - heart of the co-op mod.
// One instance per level (spawned by CoopHarry.TravelPostAccept).
// Sends the local harry state over UDP at 20 Hz and drives the CoopPuppet
// that represents the remote player.
//
// Text protocol over UDP ("|" delimited):
//   HPCOOP|1|HELLO|name|character       (character: HP2 Coop Launcher)
//   HPCOOP|1|HELLOACK|name|character
//   HPCOOP|1|PING|seq                      latency probe
//   HPCOOP|1|PONG|seq                      latency reply
//   HPCOOP|1|S|map|x|y|z|yaw|pitch|vx|vy|vz|anim|rate|hp
//   HPCOOP|1|MAP|mapfile.unr               peer changed map; follow via LoadLevel
//   HPCOOP|1|SP|class|x|y|z|pitch|yaw|charge|target|ox|oy|oz   spell projectile
//   HPCOOP|1|PICK|name|class|x|y|z         prop picked up (beans/cards/frogs)
//   HPCOOP|1|LTRIG|triggerName             lumos trigger fired
//   HPCOOP|1|BYE
//================================================================================

class CoopManager extends Actor
  config(HP2Coop);

// Our protocol version. The plain co-op mod speaks "HPCOOP|1"; ours has many
// more messages, so it has its own version. Bump the number whenever a
// message is added or changed: different versions do not talk to each other
// and the player sees MsgVersion instead of silent errors.
const PROTO = "HPCOOP|ext1";
const SEND_RATE = 0.05;
const HELLO_RATE = 1.0;
// Partner placement during cutscenes (units beside / behind your character).
const CUT_SIDE = 55.0;
const CUT_BACK = 12.0;
const PING_RATE = 2.0;
const HIDE_TIMEOUT = 3.0;
const DROP_TIMEOUT = 10.0;
const TRAVEL_GUARD = 5.0;

var config string LastHost;
var config int LastPort;
var config string PlayerName;
var config bool bSessionActive;
var config bool bWasHost;
var config bool bShowDebug;
// HP2 Coop Launcher: character ids, see HP2CoopExt.CoopCharacters.
var config string Character;
var config string RemoteCharacter;
// HP2 Coop Launcher: chapter start. Applied once (then cleared): set the
// game state and spells, then reload the map so the level is screened for
// that state (CurrentGameState and the spell book are travel variables).
var config bool bLoopbackOnly;   // launcher: accept co-op packets only from 127.0.0.1
var config string StartGState;
var config string StartSpells;
var bool bChapterReload;
// Cutscene skip vote. Texts: from HP2Coop.<lang> (LoadTexts); {name} and
// {n} are replaced.
var string SkipVoteText;
var string SkipHintText;
// Player-visible messages: the launcher writes them in its own language
// into HP2Coop.<lang> of this sandbox (HP2Coop.int is the engine fallback).
var string MsgWaiting, MsgConnected, MsgLost, MsgDisconnected;
var string MsgFollowing, MsgLumos, MsgPartnerHere, MsgPortFailed, MsgLeft;
var string DownSelfText, DownPartnerText, ReviveText, MsgRevivedYou, MsgYouRevived, MsgBothDown;
var string DownSelfWaitText, DownPartnerWaitText, ReviveReadyText;
var string UnstuckButtonText, ToFriendButtonText, UnstuckTipText, ToFriendTipText;
var string MsgUnstuckNone, MsgUnstuckBlocked, MsgPartnerUnstuck, MsgPartnerToYou, MsgUnstuckWait, CooldownInfoText;
// Our own package HP2CoopExt.u (see CoopExt). Transient: never saved, so a
// save game does not depend on it; it is loaded again after a load.
var transient CoopExt Ext;
var transient bool bExtMissing;
var string MsgVersion;   // partner has another version of the mod
var bool bVersionWarned;
// Host's lobby choice: may the partner revive you with a spell?
var config bool bAllowRevive;
var bool bSkipLocal, bSkipRemote;
var float SkipRemoteAt;
var bool bWasInCutscene;
// Cutscene sync: cutscenes seen playing here (announced once per run).
var CutScene CutSeen[64];
var byte CutWasPlaying[64];
var int CutSeenCount;
var float CutPollAt;
var string QueuedPeerCut;     // partner's cutscene, waits for ours to end
var float QueuedPeerCutAt;
var CutScene DeferredCut;     // our held cutscene, plays after the partner's
// Waiting for the partner before a cutscene (see HoldCutscene).
const CUT_NEAR = 100.0;      // right beside, in sight (PartnerNear)
var CutScene PendingCut;      // held here, we wait (frozen)
var float PendingCutSentAt;
var bool bCutPlayNow;         // play without holding
var string PartnerWaitCut;    // the partner waits for us at this cutscene
var float PartnerWaitAt;
var string CutWaitSelfText, CutWaitPartnerText;

// Unconscious / revive (co-op only)
const REVIVE_TIME = 4.0;      // seconds the partner must hold a spell on you
const REVIVE_HEALTH = 0.3;    // share of max health after a revive / restart
const CUTSCENE_HEALTH = 0.5;  // ... when a cutscene wakes you and reviving is off
var bool bDowned;             // we are unconscious
var bool bRemoteDowned;       // the partner is unconscious
var float ReviveCharge;       // how long we have held a spell on the partner
var float ReviveSeenAt;
var bool bReviveCharged;      // fully charged: the next spell that hits revives
var float CutWakeSentAt;
var float CutWakeAt;          // partner's cutscene started while we are down
// Shared saves: every save is made in both games (see SaveTick), so that
// "both unconscious" can load the last save as in the solo game.
var bool bSaveFromPeer;       // the save we make now is the partner's
var bool bSavePending;        // make a save as soon as it is safe
// Unstuck (ESC menu): recent safe spots of ours and the partner's newest.
const SAFE_SPOTS = 30;
const SAFE_EVERY = 1.0;       // seconds between two spots
const SAFE_NO_HURT = 3.0;     // no spot this long after taking damage
const UNSTUCK_MIN_DIST = 120.0;
const UNSTUCK_COOLDOWN = 10.0;
var vector SafeLoc[30];
var rotator SafeRot[30];
var int SafeCount, SafeNext, LastHealth;
var float SafePollAt, LastHurtAt, SafeSentAt;
var float UnstuckCooldown;    // seconds left; counts on in the (paused) menu too
var vector PartnerSafeLoc;
var rotator PartnerSafeRot;
var string PartnerSafeMap;
var byte PendingUnstuck;      // 1 = unstuck, 2 = to the partner
var bool bRelinkLocal;        // new level or loaded save: link the anims again
var bool bReviveSent;
var float ReviveSentAt;
var float RestartAt;          // both unconscious: restart the level at this time
var float ChapterReloadAt;

var harry Player;
var CoopLink Link;
var CoopPuppet Puppet;

var bool bConnected;
var bool bIsHost;
var float LastRecvTime;
var float SendAccum;
var float HelloAccum;
// The name exchange (HELLO/HELLOACK) is done. The position stream can start
// before it, so the guest keeps sending HELLO until the host answered.
var bool bHelloDone;
var float PingAccum;
var float StatsAccum;
var int RecvCount;
var int SentCount;
var int PingSeq;
var float PingSentAt;
var int EstPingMs;
var int EstLossPct;
var int ExpectedRecv;
var int DroppedEst;

var string LastAnnouncedMap;
var float JustTraveledUntil;
var bool bApplyingRemote;

var string RemoteName;
var string RemoteMap;
var vector RLoc;
var rotator RRot;
var vector RVel;
var name RAnim;
// Animation names already accepted from the peer. Every new name stays in
// the engine's name table for good, so only a limited number is accepted.
var string KnownAnims[128];
var int NumKnownAnims;
var float RAnimRate;
var int RHealth;
// HP2 Coop Launcher: partner health as shown in the HUD (status manager
// count and maximum); -1 = not known (older peer).
var int RHudHealth;
var int RHudHealthMax;
var name RChanAnim;
var float RChanRate;
var bool bRChanLoop;
var string RemoteChar;
var Mesh HarryMesh;

// ---------------------------------------------------------------------------

// The texts come from the mod's own localization file HP2Coop.<lang>
// (written by the launcher; the engine falls back to HP2Coop.int).
function string Text(string key)
{
    local string s;

    s = Localize("CoopManager", key, "HP2Coop");
    if (Left(s, 2) == "<?")   // not found in any language
        return "";
    return s;
}

function LoadTexts()
{
    SkipVoteText = Text("SkipVoteText");
    SkipHintText = Text("SkipHintText");
    MsgWaiting = Text("MsgWaiting");
    MsgConnected = Text("MsgConnected");
    MsgLost = Text("MsgLost");
    MsgDisconnected = Text("MsgDisconnected");
    MsgFollowing = Text("MsgFollowing");
    MsgLumos = Text("MsgLumos");
    MsgPartnerHere = Text("MsgPartnerHere");
    MsgPortFailed = Text("MsgPortFailed");
    MsgLeft = Text("MsgLeft");
    DownSelfText = Text("DownSelfText");
    DownPartnerText = Text("DownPartnerText");
    ReviveText = Text("ReviveText");
    MsgRevivedYou = Text("MsgRevivedYou");
    MsgYouRevived = Text("MsgYouRevived");
    MsgBothDown = Text("MsgBothDown");
    DownSelfWaitText = Text("DownSelfWaitText");
    DownPartnerWaitText = Text("DownPartnerWaitText");
    ReviveReadyText = Text("ReviveReadyText");
    UnstuckButtonText = Text("UnstuckButtonText");
    ToFriendButtonText = Text("ToFriendButtonText");
    UnstuckTipText = Text("UnstuckTipText");
    ToFriendTipText = Text("ToFriendTipText");
    MsgUnstuckNone = Text("MsgUnstuckNone");
    MsgUnstuckBlocked = Text("MsgUnstuckBlocked");
    MsgPartnerUnstuck = Text("MsgPartnerUnstuck");
    MsgPartnerToYou = Text("MsgPartnerToYou");
    MsgUnstuckWait = Text("MsgUnstuckWait");
    CooldownInfoText = Text("CooldownInfoText");
    MsgVersion = Text("MsgVersion");
    CutWaitSelfText = Text("CutWaitSelfText");
    CutWaitPartnerText = Text("CutWaitPartnerText");
}

// Loads HP2CoopExt.u by its fixed name. Missing or broken: plain co-op.
function LoadExt()
{
    local class<CoopExt> c;

    if (Ext != None || bExtMissing)
        return;
    c = class<CoopExt>(DynamicLoadObject("HP2CoopExt.CoopExtMain", class'Class', true));
    if (c == None)
    {
        LogMsg("extension HP2CoopExt not found - plain co-op");
        bExtMissing = true;
        return;
    }
    Ext = new c;
    Ext.Init(self);
    LogMsg("extension loaded: "$Ext.Describe());
}

// The extension, loaded again after a saved game was loaded (Ext is not
// saved). None: plain co-op.
function CoopExt GetExt()
{
    LoadExt();
    return Ext;
}

function InitCoop(harry p)
{
    Player = p;
    LoadTexts();
    LoadExt();
    if (PlayerName == "")
        PlayerName = "Harry";
    if (HarryMesh == None)
        HarryMesh = Mesh(DynamicLoadObject("HPModels.skharryMesh", class'Mesh'));
    if (RemoteChar == "")
        RemoteChar = SanitizeChar(RemoteCharacter);
    ApplyChapterStart();
}

function int MyHudHealth(bool bMax)
{
    if (Player == None || Player.managerStatus == None)
        return -1;
    if (bMax)
        return Player.managerStatus.GetHealthPotentialCount();
    return Player.managerStatus.GetHealthCount();
}

function bool InCutscene()
{
    return Player != None && HPHud(Player.myHUD) != None && HPHud(Player.myHUD).bCutSceneMode;
}

function VoteSkip()
{
    if (bSkipLocal || Link == None)
        return;
    bSkipLocal = true;
    Link.SendTo(PROTO$"|SKIP");
    SentCount++;
    CheckSkip();
}

// The host decides, so both games skip at the same moment.
function CheckSkip()
{
    if (bIsHost && bSkipLocal && bSkipRemote && InCutscene())
    {
        Link.SendTo(PROTO$"|SKIPGO");
        SentCount++;
        DoSkip();
    }
}

function DoSkip()
{
    bSkipLocal = false;
    bSkipRemote = false;
    if (InCutscene() && Player.Player != None && HPConsole(Player.Player.Console) != None)
        HPConsole(Player.Player.Console).StartFastForward();
}

function int SkipVotes()
{
    local int n;
    if (bSkipLocal)
        n++;
    if (bSkipRemote)
        n++;
    return n;
}

function ApplyChapterStart()
{
    local string gs, spells, one;
    local int i;

    if (Player == None || StartGState == "")
        return;
    gs = StartGState;
    spells = StartSpells;
    StartGState = "";
    StartSpells = "";
    SaveConfig();
    // Only the game's own chapter states are accepted.
    if (Left(Caps(gs), 6) != "GSTATE" || Len(gs) != 9)
        return;
    Player.SetGameState(gs);
    while (spells != "")
    {
        i = InStr(spells, ",");
        if (i < 0)
        {
            one = spells;
            spells = "";
        }
        else
        {
            one = Left(spells, i);
            spells = Mid(spells, i + 1);
        }
        if (one != "")
            Player.AddToSpellBookByString(one);
    }
    LogMsg("chapter start "$gs);
    bChapterReload = true;
    ChapterReloadAt = Level.TimeSeconds + 0.5;
}

function string MyChar()
{
    return SanitizeChar(Character);
}

// Characters come from HP2CoopExt.u; without it everyone plays Harry.
function string SanitizeChar(string id)
{
    if (GetExt() == None)
        return "HARRY";
    return Ext.SanitizeChar(id);
}

function Animation AnimsFor(Mesh M)
{
    if (GetExt() == None)
        return Animation(DynamicLoadObject("HPModels.skHarryAnims", class'Animation'));
    return Ext.AnimsFor(M);
}

function float WandScale(string id)
{
    if (GetExt() == None)
        return 1.0;
    return Ext.WandScale(id);
}

function bool ApplyChar(Actor A, string id, optional bool bForce)
{
    if (GetExt() == None)
        return false;
    return Ext.ApplyChar(A, id, HarryMesh, bForce);
}

// The wand in the hand at the chosen character's size (bigger for grown-
// ups); the sword and Goyle keep theirs.
function WandSizeTick()
{
    local baseWand w;

    if (Player == None)
        return;
    w = baseWand(Player.Weapon);
    if (w == None)
        return;
    if (w.bUsingSword || Player.bIsGoyle)
        w.ThirdPersonScale = w.Default.ThirdPersonScale;
    else
        w.ThirdPersonScale = w.Default.ThirdPersonScale * WandScale(MyChar());
}

function ApplyLocalCharacter()
{
    if (Player == None || Player.bIsGoyle)
        return;
    // Harry's shouts (spells, hits, jumps) are played without an explicit
    // pitch, so the actor's default sound pitch applies (64 = unchanged).
    if (GetExt() != None)
        Player.TransientSoundPitch = 64.0 * Ext.VoicePitch(MyChar());
    if (ApplyChar(Player, MyChar(), bRelinkLocal))
    {
        bRelinkLocal = false;
        LogMsg("playing as "$MyChar());
        // The upper-body channel (cast, aim, hit, throw, pickup...) was made
        // for the old model: rebuild it on the new one.
        Player.CoopRebindAnimChannel(AnimsFor(Player.Mesh));
    }
}

function ApplyRemoteCharacter()
{
    if (Puppet != None)
        Puppet.CharId = RemoteChar;
    if (Puppet != None && ApplyChar(Puppet, RemoteChar))
        Puppet.ClearSpineChan();
}

// Technical messages: log only.
function LogMsg(coerce string msg)
{
    log("[HP2Coop] "$msg);
}

// Answers to the developer console commands (CoopStatus, CoopDebug...).
function ConsoleMsg(coerce string msg)
{
    LogMsg(msg);
    if (Player != None)
        Player.ClientMessage("[HP2Coop] "$msg);
}

// Player-visible message from a localized template. The map is inserted
// before the name, so a name can never add placeholders.
function ShowMsg(string tmpl, optional string nm, optional string mp)
{
    if (tmpl == "")
        return;
    tmpl = StrReplace(tmpl, "{map}", mp);
    tmpl = StrReplace(tmpl, "{name}", nm);
    LogMsg(tmpl);
    if (Player != None)
        Player.ClientMessage(tmpl);
}

function DebugLog(coerce string msg)
{
    log("[HP2Coop] "$msg);
}

// Replaces every occurrence. The search continues after the inserted text,
// so a value can never create new placeholders.
static function string StrReplace(coerce string hay, coerce string needle, coerce string with)
{
    local int i;
    local string done;

    if (needle == "")
        return hay;
    i = InStr(Caps(hay), Caps(needle));
    while (i != -1)
    {
        done = done $ Left(hay, i) $ with;
        hay = Mid(hay, i + Len(needle));
        i = InStr(Caps(hay), Caps(needle));
    }
    return done $ hay;
}

static function int StrSplit(coerce string Text, string delim, out string parts[24])
{
    local int n, i;
    local string rest;

    rest = Text;
    n = 0;
    while (rest != "" && n < 24)
    {
        i = InStr(rest, delim);
        if (i == -1)
        {
            parts[n++] = rest;
            rest = "";
        }
        else
        {
            parts[n++] = Left(rest, i);
            rest = Mid(rest, i + Len(delim));
        }
    }
    return n;
}

function string MapName()
{
    local string s;
    s = Caps(Level.LevelEnterText);
    if (s == "")
        s = Caps(Level.GetURLMap());
    return StrReplace(s, ".UNR", "");
}

// Canonical map file base name (caps, no ".unr") for travel sync.
// Prefers the URL map name because it is what LoadLevel/ServerTravel expects.
function string CurrentMapFile()
{
    local string s;
    s = Caps(Level.GetURLMap());
    if (s == "")
        s = MapName();
    return StrReplace(s, ".UNR", "");
}

// ---------------------------------------------------------------------------
// Session control
// ---------------------------------------------------------------------------

function OnPlayerReady()
{
    LogMsg("ready on map "$MapName());
    ResetSituation();
    bRelinkLocal = true;
    ApplyLocalCharacter();
    // a save of this level, so that "both unconscious" never loads an
    // older one (games started from the launcher have none yet)
    bSavePending = true;
    JustTraveledUntil = Level.TimeSeconds + TRAVEL_GUARD;
    if (bSessionActive)
    {
        LogMsg("restoring co-op session...");
        if (bWasHost)
            Host(LastPort);
        else
            ConnectTo(LastHost, LastPort);
    }
    else
    {
        LogMsg("no session (solo)");
    }
}

// New level or loaded save: this manager may come from the save, with the
// state of that moment. Forget everything about the situation then
// (unconscious, cutscene waits, revive, skip votes); the partner sends
// their state again after connecting.
function ResetSituation()
{
    local CoopPuppet P;

    // A loaded save brings back the partner's figure, but without its
    // animations: make it new (its wand goes with it).
    foreach AllActors(class'CoopPuppet', P)
        P.Destroy();
    Puppet = None;
    // Saves from older versions may have the game's own wand without its
    // model (it was hidden behind a substitute wand then).
    if (Player != None && Player.Weapon != None && Player.Weapon.ThirdPersonMesh == None
        && !(baseWand(Player.Weapon) != None && baseWand(Player.Weapon).bUsingSword))
        Player.Weapon.ThirdPersonMesh = Player.Weapon.Default.ThirdPersonMesh;
    RemoteMap = "";   // the partner appears when their game sends its position

    bDowned = false;
    bRemoteDowned = false;
    RestartAt = 0;
    ReviveCharge = 0;
    bReviveCharged = false;
    bReviveSent = false;
    CutWakeAt = 0;
    PendingCut = None;
    DeferredCut = None;
    QueuedPeerCut = "";
    PartnerWaitCut = "";
    PartnerWaitAt = -100;
    bCutPlayNow = false;
    bSkipLocal = false;
    bSkipRemote = false;
    bSavePending = false;
    bSaveFromPeer = false;
    SafeCount = 0;
    SafeNext = 0;
    LastHealth = -1;
    LastHurtAt = -100;
    UnstuckCooldown = 0;
    PartnerSafeMap = "";
    PendingUnstuck = 0;
}

function Host(optional int port)
{
    if (port == 0)
        port = 7777;
    DisconnectLink();

    Link = Spawn(class'CoopLink');
    Link.Init(Self);
    bIsHost = true;
    bConnected = false;
    bHelloDone = false;
    ResetStats();

    if (Link.StartHost(port))
    {
        LastPort = port;
        bWasHost = true;
        bSessionActive = true;
        SaveConfig();
        Enable('Tick');
    }
    else
    {
        Link.Destroy();
        Link = None;
    }
}

function ConnectTo(string ip, optional int port)
{
    if (port == 0)
        port = 7777;
    DisconnectLink();

    Link = Spawn(class'CoopLink');
    Link.Init(Self);
    bIsHost = false;
    bConnected = false;
    bHelloDone = false;
    HelloAccum = 0.0;
    ResetStats();

    if (Link.StartClient(ip, port))
    {
        LastHost = ip;
        LastPort = port;
        bWasHost = false;
        bSessionActive = true;
        SaveConfig();
        Enable('Tick');
    }
    else
    {
        Link.Destroy();
        Link = None;
    }
}

function DisconnectNow()
{
    if (Link != None)
        Link.SendTo(PROTO$"|BYE");
    bSessionActive = false;
    SaveConfig();
    DisconnectLink();
    ShowMsg(MsgDisconnected);
}

function DisconnectLink()
{
    if (Link != None)
    {
        Link.Destroy();
        Link = None;
    }
    bConnected = false;
    bHelloDone = false;
    HidePuppet();
}

function ResetStats()
{
    RecvCount = 0;
    SentCount = 0;
    EstPingMs = 0;
    EstLossPct = 0;
    ExpectedRecv = 0;
    DroppedEst = 0;
    PingSeq = 0;
}

function PrintStatus()
{
    if (Link == None)
    {
        ConsoleMsg("no session. Use CoopHost [port] or CoopConnect <ip> [port]");
        return;
    }
    if (bIsHost)
        ConsoleMsg("role=host, connected="$bConnected$", peer="$RemoteName$", peerMap="$RemoteMap$", sent="$SentCount$", recv="$RecvCount$", ping="$EstPingMs$"ms, loss~"$EstLossPct$"%");
    else
        ConsoleMsg("role=client, connected="$bConnected$", peer="$RemoteName$", peerMap="$RemoteMap$", sent="$SentCount$", recv="$RecvCount$", ping="$EstPingMs$"ms, loss~"$EstLossPct$"%");
}

function ToggleDebug()
{
    bShowDebug = !bShowDebug;
    SaveConfig();
    ConsoleMsg("debug HUD="$bShowDebug);
}

// ---------------------------------------------------------------------------
// Packet handling
// ---------------------------------------------------------------------------

function OnPeerFound(string addr)
{
    LogMsg("incoming player from "$addr);
}

function SetRemoteChar(string id)
{
    id = SanitizeChar(id);
    if (id == RemoteChar)
        return;
    RemoteChar = id;
    ApplyRemoteCharacter();
}

function OnPacket(string Text)
{
    local string parts[24];
    local int n;
    local int seq;
    local float ms;
    local vector sloc, soff;
    local rotator srot;

    n = StrSplit(Text, "|", parts);
    if (n < 3)
        return;
    if ((parts[0] $ "|" $ parts[1]) != PROTO)
    {
        if (parts[0] == "HPCOOP" && !bVersionWarned)
        {
            bVersionWarned = true;
            LogMsg("partner speaks protocol "$Left(parts[1], 16)$", we speak "$PROTO);
            ShowMsg(MsgVersion);
        }
        return;
    }

    LastRecvTime = Level.TimeSeconds;
    RecvCount++;

    if (parts[2] == "HELLO")
    {
        if (n >= 4)
            RemoteName = CleanName(parts[3]);
        if (n >= 5)
            SetRemoteChar(parts[4]);
        bConnected = true;
        if (!bHelloDone)
        {
            bHelloDone = true;
            LogMsg(RemoteName$" joined the game");
            ShowMsg(MsgConnected, RemoteName);
        }
        Link.SendTo(PROTO$"|HELLOACK|"$PlayerName$"|"$MyChar());
    }
    else if (parts[2] == "HELLOACK")
    {
        if (n >= 4)
            RemoteName = CleanName(parts[3]);
        if (n >= 5)
            SetRemoteChar(parts[4]);
        bConnected = true;
        if (!bHelloDone)
        {
            bHelloDone = true;
            LogMsg("connected to "$RemoteName$"'s game");
            ShowMsg(MsgConnected, RemoteName);
        }
    }
    else if (parts[2] == "PING")
    {
        if (n >= 4)
            Link.SendTo(PROTO$"|PONG|"$parts[3]);
    }
    else if (parts[2] == "PONG")
    {
        if (n >= 4)
        {
            seq = int(parts[3]);
            if (seq == PingSeq && PingSentAt > 0.0)
            {
                ms = (Level.TimeSeconds - PingSentAt) * 1000.0;
                if (EstPingMs == 0)
                    EstPingMs = int(ms);
                else
                    EstPingMs = (EstPingMs * 3 + int(ms)) / 4;
            }
        }
    }
    else if (parts[2] == "S")
    {
        if (n < 15)
            return;
        if (!bConnected)
        {
            bConnected = true;
            LogMsg("player state stream started");
        }
        RemoteMap = parts[3];
        RLoc.X = PeerFloat(parts[4], 1000000);
        RLoc.Y = PeerFloat(parts[5], 1000000);
        RLoc.Z = PeerFloat(parts[6], 1000000);
        RRot.Yaw = int(parts[7]);
        RRot.Pitch = int(parts[8]);
        RRot.Roll = 0;
        RVel.X = PeerFloat(parts[9], 1000000);
        RVel.Y = PeerFloat(parts[10], 1000000);
        RVel.Z = PeerFloat(parts[11], 1000000);
        RAnim = PeerAnim(parts[12]);
        RAnimRate = PeerFloat(parts[13], 10);
        RHealth = int(parts[14]);
        RHudHealth = -1;
        RHudHealthMax = -1;
        if (n >= 20)
        {
            RHudHealth = Clamp(int(parts[18]), 0, 10000);
            RHudHealthMax = Clamp(int(parts[19]), 0, 10000);
        }
        if (bRemoteDowned != (n >= 21 && parts[20] == "1"))
            LogMsg(RemoteName$" unconscious: "$(n >= 21 && parts[20] == "1"));
        bRemoteDowned = (n >= 21 && parts[20] == "1");
        RChanAnim = '';
        RChanRate = 1.0;
        bRChanLoop = false;
        if (n >= 18)
        {
            RChanAnim = PeerAnim(parts[15]);
            RChanRate = PeerFloat(parts[16], 10);
            bRChanLoop = (int(parts[17]) != 0);
        }
        UpdatePuppet();
    }
    else if (parts[2] == "MAP")
    {
        if (n >= 4)
            FollowPeerMap(parts[3]);
    }
    else if (parts[2] == "SP")
    {
        if (n < 14)
            return;
        sloc.X = PeerFloat(parts[4], 1000000);
        sloc.Y = PeerFloat(parts[5], 1000000);
        sloc.Z = PeerFloat(parts[6], 1000000);
        srot.Pitch = int(parts[7]);
        srot.Yaw = int(parts[8]);
        srot.Roll = 0;
        soff.X = PeerFloat(parts[11], 1000000);
        soff.Y = PeerFloat(parts[12], 1000000);
        soff.Z = PeerFloat(parts[13], 1000000);
        ApplyRemoteSpell(parts[3], sloc, srot, FClamp(PeerFloat(parts[9], 100), 0, 100), parts[10], soff);
    }
    else if (parts[2] == "PICK")
    {
        if (n < 8)
            return;
        sloc.X = PeerFloat(parts[5], 1000000);
        sloc.Y = PeerFloat(parts[6], 1000000);
        sloc.Z = PeerFloat(parts[7], 1000000);
        ApplyRemotePickup(parts[3], parts[4], sloc);
    }
    else if (parts[2] == "LTRIG")
    {
        if (n >= 4)
            ApplyRemoteLumosTrig(parts[3]);
    }
    else if (parts[2] == "SKIP")
    {
        bSkipRemote = true;
        SkipRemoteAt = Level.TimeSeconds;
        CheckSkip();
    }
    else if (parts[2] == "DEATH")
    {
        // the partner died for real (boss fight): load the save as well
        if (n >= 4 && parts[3] == MapName() && Player != None && !InCutscene())
        {
            LogMsg(RemoteName$" died: loading the last save");
            Player.CoopSoloDeath(false);
        }
    }
    else if (parts[2] == "SAFE")
    {
        // the partner's newest safe spot (numbers only, this map only)
        if (n >= 8 && parts[3] == MapName())
        {
            PartnerSafeLoc.X = PeerFloat(parts[4], 1000000);
            PartnerSafeLoc.Y = PeerFloat(parts[5], 1000000);
            PartnerSafeLoc.Z = PeerFloat(parts[6], 1000000);
            PartnerSafeRot.Yaw = int(parts[7]) & 65535;
            PartnerSafeMap = parts[3];
        }
    }
    else if (parts[2] == "UNSTUCK")
    {
        if (n >= 5 && parts[4] == MapName())
        {
            if (parts[3] == "1")
                ShowMsg(MsgPartnerToYou, RemoteName);
            else
                ShowMsg(MsgPartnerUnstuck, RemoteName);
        }
    }
    else if (parts[2] == "SAVEBOOK")
    {
        // only a save book of this map with exactly that plain name
        if (n >= 5 && parts[3] == MapName() && SafeMapName(parts[4]))
            TakeSaveBook(parts[4]);
    }
    else if (parts[2] == "SAVE")
    {
        if (n >= 4 && parts[3] == MapName())
            bSavePending = true;
    }
    else if (parts[2] == "CUTSTART")
    {
        if (n >= 5 && parts[3] == MapName())
            PlayPeerCutscene(parts[4]);
    }
    else if (parts[2] == "CUTWAIT")
    {
        if (n >= 5 && parts[3] == MapName() && SafeMapName(parts[4]))
        {
            PartnerWaitCut = parts[4];
            PartnerWaitAt = Level.TimeSeconds;
        }
    }
    else if (parts[2] == "CUTWAKE")
    {
        // The partner's cutscene started while we are unconscious. Our own
        // copy of the cutscene (CUTSTART) normally starts too and wakes us
        // inside it (ReviveTick); only if it does not, get up beside the
        // partner.
        if (bDowned && CutWakeAt == 0)
            CutWakeAt = Level.TimeSeconds;
    }
    else if (parts[2] == "REVIVE")
    {
        // Only means something while we are unconscious.
        if (bDowned && bAllowRevive && Player != None)
        {
            bDowned = false;
            Player.CoopRevive(REVIVE_HEALTH);
            LogMsg("revived by "$RemoteName$" (health "$MyHudHealth(false)$"/"$MyHudHealth(true)$")");
            ShowMsg(MsgRevivedYou, RemoteName);
        }
    }
    else if (parts[2] == "SKIPGO")
    {
        if (!bIsHost)
            DoSkip();
    }
    else if (parts[2] == "BYE")
    {
        LogMsg(RemoteName$" left the game");
        ShowMsg(MsgLeft, RemoteName);
        bConnected = false;
        bHelloDone = false;
        HidePuppet();
        if (!bIsHost)
            HelloAccum = 0.0;
    }
}

// ---------------------------------------------------------------------------
// Map travel sync
// ---------------------------------------------------------------------------

// A map name from the peer is passed to LoadLevel, which takes a URL: only
// plain names (letters, digits, _ and -) are accepted, no options/addresses.
static function bool SafeMapName(string s)
{
    local int i, c;

    if (s == "" || Len(s) > 64)
        return false;
    for (i = 0; i < Len(s); i++)
    {
        c = Asc(Mid(s, i, 1));
        if (!((c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 || c == 45))
            return false;
    }
    return true;
}

// ---------------------------------------------------------------------------
// Cutscene sync: a cutscene started in one game starts in the other too
// (mid-level cutscenes are triggered only where a player touches them).
// Only a name goes over the wire; the receiver plays a CutScene actor of
// its own current map with that name, through the game's own Play(), which
// refuses disabled cutscenes and play-once cutscenes already played.
// ---------------------------------------------------------------------------

function CutsceneSyncTick()
{
    local CutScene c;
    local int i;

    if (Level.TimeSeconds < CutPollAt)
        return;
    CutPollAt = Level.TimeSeconds + 0.1;
    // our held cutscene that the partner's cutscene interrupted
    if (DeferredCut != None && QueuedPeerCut == "" && !AnyCutscenePlaying())
    {
        c = DeferredCut;
        DeferredCut = None;
        if (!c.bPlaying && !(c.bPlayOnce && c.nPlayedCount > 0))
            PlayCutNow(c);
    }
    // a partner's cutscene that arrived while one of ours was playing
    if (QueuedPeerCut != "")
    {
        if (Level.TimeSeconds - QueuedPeerCutAt > 60.0)
            QueuedPeerCut = "";
        else if (!AnyCutscenePlaying())
            PlayPeerCutscene(QueuedPeerCut);
    }
    foreach AllActors(class'CutScene', c)
    {
        for (i = 0; i < CutSeenCount; i++)
            if (CutSeen[i] == c)
                break;
        if (i == CutSeenCount)
        {
            if (CutSeenCount >= 64)
                continue;
            CutSeen[i] = c;
            CutWasPlaying[i] = 0;
            CutSeenCount++;
        }
        if (c.bPlaying && CutWasPlaying[i] == 0 && bConnected && Link != None)
        {
            Link.SendTo(PROTO$"|CUTSTART|"$MapName()$"|"$string(c.Name));
            LogMsg("cutscene "$string(c.Name)$" started: told "$RemoteName);
        }
        CutWasPlaying[i] = byte(c.bPlaying);
    }
}

function bool AnyCutscenePlaying()
{
    local CutScene c;

    if (InCutscene())
        return true;
    foreach AllActors(class'CutScene', c)
        if (c.bPlaying)
            return true;
    return false;
}

function PlayCutNow(CutScene c)
{
    bCutPlayNow = true;
    c.Play();
    bCutPlayNow = false;
}

// Called by every cutscene before it plays. True: held (we wait for the
// partner to walk into the same trigger). Played at once: solo, level
// start, partner away from the map or unconscious (the cutscene wakes
// them), partner right beside us (cutscenes started by events, not by a
// trigger the partner can reach), the partner already waits (they walked
// in first), or a cutscene the partner started.
function bool HoldCutscene(CutScene c)
{
    if (bCutPlayNow || c.bPlaying || (c.bPlayOnce && c.nPlayedCount > 0))
        return false;
    if (!bConnected || Link == None || Player == None || Puppet == None || Puppet.bHidden
        || RemoteMap != MapName() || bRemoteDowned || bDowned)
        return false;
    if (c.bLevelLoadStarts || Level.TimeSeconds < JustTraveledUntil)
        return false;
    if (PartnerNear())
        return false;
    // the partner already waits at another cutscene: no waiting for each
    // other; ours plays now and brings the partner in
    if (PendingCut == None && PartnerWaiting())
        return false;
    if (PendingCut == None)
    {
        PendingCut = c;
        PendingCutSentAt = 0;
        Player.CoopFreeze(true);
        LogMsg("cutscene "$string(c.Name)$": waiting for "$RemoteName);
    }
    return true;
}

function CutWaitTick()
{
    local CutScene c;

    if (PendingCut == None)
        return;
    c = PendingCut;
    if (c.bPlaying || (c.bPlayOnce && c.nPlayedCount > 0))
    {
        // started meanwhile (the partner triggered it too)
        PendingCut = None;
        Player.CoopFreeze(false);
        return;
    }
    if (!bConnected || Link == None || Puppet == None || Puppet.bHidden || RemoteMap != MapName()
        || bRemoteDowned || PartnerNear()
        || (PartnerWaiting() && PartnerWaitCut ~= string(c.Name))   // the partner walked into it too
        || (bIsHost && PartnerWaiting()))   // held at different ones: the host's plays first
    {
        PendingCut = None;
        Player.CoopFreeze(false);
        LogMsg("cutscene "$string(c.Name)$": partner is here, playing");
        PlayCutNow(c);
        return;
    }
    if (Level.TimeSeconds - PendingCutSentAt > 1.0)
    {
        PendingCutSentAt = Level.TimeSeconds;
        Link.SendTo(PROTO$"|CUTWAIT|"$MapName()$"|"$string(c.Name));
    }
}

// Partner close and not behind a wall or door.
function bool PartnerNear()
{
    return Puppet != None && Player != None
        && VSize(Puppet.Location - Player.Location) < CUT_NEAR
        && FastTrace(Puppet.Location, Player.Location);
}

function bool PartnerWaiting()
{
    return PartnerWaitCut != "" && Level.TimeSeconds - PartnerWaitAt < 2.5;
}

function PlayPeerCutscene(string cutName)
{
    local CutScene c;

    if (!SafeMapName(cutName))
        return;
    // Two cutscenes at once fight over the camera (black screen): ours
    // ends first, then the partner's plays.
    if (AnyCutscenePlaying())
    {
        if (QueuedPeerCut != cutName)
        {
            QueuedPeerCut = cutName;
            QueuedPeerCutAt = Level.TimeSeconds;
        }
        return;
    }
    QueuedPeerCut = "";
    foreach AllActors(class'CutScene', c)
    {
        if (string(c.Name) ~= cutName)
        {
            if (c.bPlaying || (c.bPlayOnce && c.nPlayedCount > 0))
                return;
            LogMsg("playing "$RemoteName$"'s cutscene "$cutName);
            // the cutscene expects to start where the partner triggered it
            if (Player != None && Puppet != None && !Puppet.bHidden && RemoteMap == MapName() && !PartnerNear())
            {
                if (!Player.SetLocation(SpotBeside(RLoc, RRot)))
                    Player.SetLocation(RLoc);
                Player.Velocity = vect(0,0,0);
            }
            if (PendingCut != None)
            {
                if (PendingCut != c)
                    DeferredCut = PendingCut;
                PendingCut = None;
                Player.CoopFreeze(false);
            }
            PlayCutNow(c);
            MarkCutAnnounced(c);
            return;
        }
    }
}

// A cutscene the partner started is not announced back (no ping-pong for
// cutscenes that may play more than once).
function MarkCutAnnounced(CutScene c)
{
    local int i;

    for (i = 0; i < CutSeenCount; i++)
        if (CutSeen[i] == c)
        {
            CutWasPlaying[i] = 1;
            return;
        }
    if (CutSeenCount < 64)
    {
        CutSeen[CutSeenCount] = c;
        CutWasPlaying[CutSeenCount] = 1;
        CutSeenCount++;
    }
}

// Name from the peer: shown in messages and the HUD only; keep it short and
// free of control characters.
static function string CleanName(string s)
{
    local int i, c;
    local string o;

    for (i = 0; i < Len(s) && Len(o) < 20; i++)
    {
        c = Asc(Mid(s, i, 1));
        if (c >= 32 && c != 127 && c != 124)   // 124 = '|', the protocol separator
            o = o $ Mid(s, i, 1);
    }
    if (o == "")
        o = "Player";
    return o;
}

// Numbers from the peer: no NaN/infinity, limited range.
static function float PeerFloat(string s, float lim)
{
    local float f;

    f = float(s);
    if (!(f == f))          // NaN
        return 0;
    return FClamp(f, -lim, lim);
}

function name PeerAnim(string s)
{
    local int i;

    if (s == "" || s == "None" || Len(s) > 32 || !SafeMapName(s))
        return '';
    for (i = 0; i < NumKnownAnims; i++)
        if (KnownAnims[i] == s)
            return name(s);
    if (NumKnownAnims >= ArrayCount(KnownAnims))
        return '';
    KnownAnims[NumKnownAnims++] = s;
    return name(s);
}

// Class names from the peer: only classes of the game package HGame.
static function bool SafeClassPath(string s)
{
    return Left(s, 6) ~= "HGame." && SafeMapName(Mid(s, 6));
}

function FollowPeerMap(string peerMap)
{
    if (!SafeMapName(peerMap))
        return;
    if (Caps(peerMap) == Caps(CurrentMapFile()))
        return;
    // Anti ping-pong: right after our own travel the host keeps his map.
    if (bIsHost && Level.TimeSeconds < JustTraveledUntil)
    {
        DebugLog("ignoring MAP "$peerMap$" (just traveled, host priority)");
        return;
    }
    LogMsg("following "$RemoteName$" to map "$peerMap);
    ShowMsg(MsgFollowing, RemoteName, peerMap);
    if (Player != None)
        Player.LoadLevel(peerMap$".unr");
}

// ---------------------------------------------------------------------------
// World state sync (spells / pickups / lumos triggers)
// ---------------------------------------------------------------------------

function Actor FindActorByName(string aname)
{
    local Actor a;

    if (aname == "")
        return None;
    foreach AllActors(class'Actor', a)
        if (string(a.Name) == aname)
            return a;
    return None;
}

function BroadcastSpell(baseSpell s)
{
    local string tname;

    if (Link == None || !Link.bRemoteKnown)
        return;
    tname = "";
    if (s.TargetActor != None)
        tname = string(s.TargetActor.Name);
    Link.SendTo(PROTO$"|SP|"$string(s.Class)
        $"|"$s.Location.X$"|"$s.Location.Y$"|"$s.Location.Z
        $"|"$s.Rotation.Pitch$"|"$s.Rotation.Yaw
        $"|"$s.SpellCharge
        $"|"$tname
        $"|"$s.TargetOffset.X$"|"$s.TargetOffset.Y$"|"$s.TargetOffset.Z);
    SentCount++;
}

function ApplyRemoteSpell(string clsPath, vector loc, rotator rrot, float charge, string targetName, vector off)
{
    local class<baseSpell> c;
    local baseSpell s;
    local Actor t;
    local Actor own;

    if (Player == None || !SafeClassPath(clsPath))
        return;
    c = class<baseSpell>(DynamicLoadObject(clsPath, class'Class'));
    if (c == None)
    {
        DebugLog("ApplyRemoteSpell: cannot load "$clsPath);
        return;
    }
    t = FindActorByName(targetName);
    own = Player;
    if (Puppet != None && !Puppet.bHidden)
        own = Puppet;
    bApplyingRemote = true;
    s = Spawn(c, own, , loc, rrot);
    if (s != None)
    {
        s.Instigator = Pawn(own);
        s.InitSpell(own, t, off, charge);
    }
    bApplyingRemote = false;
}

function BroadcastPickup(HProp p)
{
    if (Link == None || !Link.bRemoteKnown)
        return;
    Link.SendTo(PROTO$"|PICK|"$string(p.Name)$"|"$string(p.Class)
        $"|"$p.Location.X$"|"$p.Location.Y$"|"$p.Location.Z);
    SentCount++;
}

function ApplyRemotePickup(string aname, string clsPath, vector loc)
{
    local HProp p;
    local HProp best;
    local class<Actor> c;
    local float d;
    local float bestd;

    if (Player == None)
        return;
    p = HProp(FindActorByName(aname));
    if (p != None)
    {
        // already collected here (own pickup or an earlier sync)
        if (p.IsInState('PickupProp') || p.bHidden)
            return;
    }
    else
    {
        // fallback: nearest pickup-able prop of the same class at that spot
        c = None;
        if (SafeClassPath(clsPath))
            c = class<Actor>(DynamicLoadObject(clsPath, class'Class'));
        best = None;
        bestd = 300.0;
        foreach RadiusActors(class'HProp', p, 300.0, loc)
        {
            if (!p.bPickupOnTouch || p.IsInState('PickupProp') || p.bHidden)
                continue;
            if (c != None && !p.IsA(c.Name))
                continue;
            d = VSize(p.Location - loc);
            if (d < bestd)
            {
                bestd = d;
                best = p;
            }
        }
        p = best;
        if (p == None)
            return;
    }
    DebugLog("remote pickup: "$p.Name);
    bApplyingRemote = true;
    p.DoPickupProp();
    bApplyingRemote = false;
}

function BroadcastLumosTrig(string trigName)
{
    if (Link == None || !Link.bRemoteKnown)
        return;
    Link.SendTo(PROTO$"|LTRIG|"$trigName);
    SentCount++;
}

function ApplyRemoteLumosTrig(string trigName)
{
    local LumosTrigger t;

    t = LumosTrigger(FindActorByName(trigName));
    if (t == None || t.bFirstEventSent)
        return;
    LogMsg("lumos secret "$trigName$" activated by peer");
    ShowMsg(MsgLumos, RemoteName);
    bApplyingRemote = true;
    t.bFirstEventSent = true;
    t.TriggerEvent(t.Event, t, None);
    bApplyingRemote = false;
}

// ---------------------------------------------------------------------------
// Puppet
// ---------------------------------------------------------------------------

function UpdatePuppet()
{
    if (RemoteMap != MapName())
    {
        HidePuppet();
        return;
    }
    if (Puppet == None)
    {
        Puppet = Spawn(class'CoopPuppet', , , RLoc, RRot);
        if (Puppet == None)
        {
            LogMsg("failed to spawn puppet!");
            return;
        }
        Puppet.Mgr = self;
        if (Player != None)
        {
            Puppet.SetOwner(Player);
            Puppet.PlaceFirstTime(RLoc, RRot, Player.Location, Player.Rotation);
        }
        else
            Puppet.PlaceFirstTime(RLoc, RRot, RLoc, RRot);
        ApplyRemoteCharacter();
        LogMsg("remote player is on your map (side of local player)");
        if (RemoteName != "")
            ShowMsg(MsgPartnerHere, RemoteName);
    }
    Puppet.bHidden = false;
    if (InCutscene() && Player != None)
    {
        // Cutscenes move both players to the same spot: show the partner
        // beside your own character, doing exactly what it does - also when
        // the partner was unconscious (the cutscene wakes them up).
        Puppet.SetDowned(false, bAllowRevive);
        Puppet.MirrorPose(Player, CutsceneSpot());
        return;
    }
    if (Puppet.MirrorOf != None)
        Puppet.MirrorPose(None, vect(0,0,0));
    Puppet.SetTarget(RLoc, RVel, RRot, RAnim, RAnimRate,
                     RChanAnim, RChanRate, bRChanLoop, RemoteName);
    Puppet.SetDowned(bRemoteDowned, bAllowRevive);
}

// ---------------------------------------------------------------------------
// Unconscious / revive
// ---------------------------------------------------------------------------

function string DownedFlag()
{
    if (bDowned)
        return "1";
    return "0";
}

// Unconscious instead of dead only with a partner on the same map.
function bool CanGoDown()
{
    return bConnected && Link != None && RemoteMap == MapName()
        && Puppet != None && !Puppet.bHidden;
}

function OnDowned()
{
    bDowned = true;
    LogMsg("unconscious (health "$MyHudHealth(false)$"/"$MyHudHealth(true)$"), waiting for "$RemoteName);
}

// A cutscene is about to take our figure while we are unconscious.
function WakeForCapture()
{
    if (!bDowned || RestartAt != 0 || Player == None)
        return;
    bDowned = false;
    CutWakeAt = 0;
    Player.CoopWakeForCutscene(CutsceneWakeHealth());
    LogMsg("woke up for the cutscene (health "$MyHudHealth(false)$"/"$MyHudHealth(true)$")");
}

function ReviveTick(float dt)
{
    // A cutscene runs only in the game of who triggered it: tell an
    // unconscious partner, who then gets up beside us (CUTWAKE).
    if (bRemoteDowned && InCutscene() && Link != None && Level.TimeSeconds - CutWakeSentAt > 0.5)
    {
        CutWakeSentAt = Level.TimeSeconds;
        Link.SendTo(PROTO$"|CUTWAKE");
    }
    // A cutscene always wakes you up, inside the cutscene (the cutscene
    // keeps control of the figure; no teleport, no state change).
    if (bDowned && InCutscene())
        WakeForCapture();
    // The partner's cutscene did not start here: get up beside the partner.
    // (not while a cutscene plays here: it wakes us when it takes the figure)
    if (bDowned && CutWakeAt > 0 && Level.TimeSeconds - CutWakeAt > 1.5 && QueuedPeerCut == "" && !AnyCutscenePlaying() && Player != None && RestartAt == 0)
    {
        bDowned = false;
        CutWakeAt = 0;
        if (RemoteMap == MapName() && !Player.SetLocation(SpotBeside(RLoc, RRot)))
            Player.SetLocation(RLoc);
        Player.CoopRevive(CutsceneWakeHealth());
        LogMsg("woke up for "$RemoteName$"'s cutscene (health "$MyHudHealth(false)$"/"$MyHudHealth(true)$")");
    }
    if (!bDowned)
        CutWakeAt = 0;
    if (bDowned)
    {
        // Both unconscious, or the partner is gone: as in the solo game,
        // the last save is loaded (both games have the same one).
        if (RestartAt == 0 && (bRemoteDowned || !bConnected || RemoteMap != MapName()))
        {
            RestartAt = Level.TimeSeconds + 2.5;
            ShowMsg(MsgBothDown);
        }
        if (RestartAt > 0 && Level.TimeSeconds >= RestartAt && Player != None)
        {
            RestartAt = -1;
            LogMsg("both unconscious: loading the last save");
            Player.CoopSoloDeath(true);
        }
        return;
    }
    if (!bRemoteDowned)
    {
        ReviveCharge = 0;
        bReviveCharged = false;
        bReviveSent = false;
        return;
    }
    if (bReviveSent)
    {
        // resend until the partner reports being up again (lost packets)
        if (Level.TimeSeconds - ReviveSentAt > 0.5)
        {
            ReviveSentAt = Level.TimeSeconds;
            Link.SendTo(PROTO$"|REVIVE");
        }
        return;
    }
    // Holding a spell locked on the unconscious partner charges the revive;
    // released when full, the spell flies and revives when it hits
    // (CoopPuppet.Touch -> SpellHitPuppet).
    if (bAllowRevive && Player != None && Puppet != None && Player.SpellCursor != None
        && Player.SpellCursor.aCurrentTarget == Puppet)
    {
        // aiming again after losing the target: charge from 0 again
        if (Level.TimeSeconds - ReviveSeenAt > 0.3)
        {
            bReviveCharged = false;
            ReviveCharge = 0;
        }
        ReviveCharge = FMin(ReviveCharge + dt, REVIVE_TIME);
        ReviveSeenAt = Level.TimeSeconds;
        if (ReviveCharge >= REVIVE_TIME)
            bReviveCharged = true;
    }
    else if (bReviveCharged)
    {
        // released: give the spell time to fly
        if (Level.TimeSeconds - ReviveSeenAt > 3.0)
        {
            bReviveCharged = false;
            ReviveCharge = 0;
        }
    }
    else if (Level.TimeSeconds - ReviveSeenAt > 0.3)
        ReviveCharge = 0;
}

// ---------------------------------------------------------------------------
// Unstuck
// ---------------------------------------------------------------------------

// Remembers where we stood safely: walking on solid, unmoving ground, not
// in a pain or water zone, not shortly after taking damage, not in a
// cutscene or one of our own states. The newest is sent to the partner.
function SafeSpotTick()
{
    local int h;

    if (Player == None)
        return;
    h = MyHudHealth(false);
    if (h >= 0 && LastHealth >= 0 && h < LastHealth)
        LastHurtAt = Level.TimeSeconds;
    LastHealth = h;
    if (Level.TimeSeconds < SafePollAt)
        return;
    SafePollAt = Level.TimeSeconds + SAFE_EVERY;
    if (bDowned || InCutscene() || PendingCut != None
        || Player.Physics != PHYS_Walking || Player.Base == None || Mover(Player.Base) != None
        || Player.Region.Zone == None || Player.Region.Zone.bPainZone || Player.Region.Zone.bWaterZone
        || Level.TimeSeconds - LastHurtAt < SAFE_NO_HURT
        || !Player.IsInState('PlayerWalking'))
        return;
    SafeLoc[SafeNext] = Player.Location;
    SafeRot[SafeNext] = Player.Rotation;
    SafeNext = (SafeNext + 1) % SAFE_SPOTS;
    SafeCount = Min(SafeCount + 1, SAFE_SPOTS);
    if (bConnected && Link != None && Level.TimeSeconds - SafeSentAt >= 2.0)
    {
        SafeSentAt = Level.TimeSeconds;
        Link.SendTo(PROTO$"|SAFE|"$MapName()$"|"$int(Player.Location.X)$"|"$int(Player.Location.Y)$"|"$int(Player.Location.Z)$"|"$(Player.Rotation.Yaw & 65535));
    }
}

function bool MenuShowUnstuck()
{
    return bConnected;
}

function bool MenuShowToFriend()
{
    return bConnected && RemoteMap == MapName() && PartnerSafeMap == MapName();
}

// From the ESC menu; done in the next frame the game runs.
function MenuRequest(bool bToFriend)
{
    if (bToFriend)
        PendingUnstuck = 2;
    else
        PendingUnstuck = 1;
}

function int UnstuckCooldownLeft()
{
    if (UnstuckCooldown <= 0)
        return 0;
    return int(UnstuckCooldown + 0.99);
}

// Game time while the game runs, real time from the menu while paused
// (CoopInGamePage), never both.
function CoolDown(float dt)
{
    UnstuckCooldown = FMax(0, UnstuckCooldown - dt);
}

// "Unstuck - ... (cooldown 10 s) - still 7 s"
function string UnstuckTip(string tip)
{
    tip = tip$" ("$StrReplace(CooldownInfoText, "{n}", int(UNSTUCK_COOLDOWN))$")";
    if (UnstuckCooldownLeft() > 0)
        tip = tip$" - "$StrReplace(MsgUnstuckWait, "{n}", UnstuckCooldownLeft());
    return tip;
}

function UnstuckTick()
{
    local bool bToFriend;
    local string why;

    if (PendingUnstuck == 0)
        return;
    bToFriend = (PendingUnstuck == 2);
    PendingUnstuck = 0;
    if (Player == None)
        return;
    if (UnstuckCooldownLeft() > 0)
    {
        ShowMsg(StrReplace(MsgUnstuckWait, "{n}", UnstuckCooldownLeft()));
        return;
    }
    if (!bConnected)
        why = "not connected";
    else if (InCutscene() || PendingCut != None)
        why = "cutscene";
    else if (bDowned)
        why = "unconscious";
    else if (!Player.IsInState('PlayerWalking'))
        why = "state "$Player.GetStateName();
    else if (bToFriend && !MenuShowToFriend())
        why = "partner not on this map";
    else if (bToFriend && Player.BossTarget != None)
        why = "boss fight";
    if (why != "")
    {
        LogMsg("unstuck not possible: "$why);
        ShowMsg(MsgUnstuckBlocked);
        return;
    }
    if (bToFriend)
        ToPartnerSpot();
    else
        ToOwnSafeSpot();
}

function bool PlaceAt(vector L, rotator R)
{
    if (!Player.SetLocation(L))
        return false;
    R.Pitch = 0;
    R.Roll = 0;
    Player.SetRotation(R);
    Player.Velocity = vect(0,0,0);
    Player.Acceleration = vect(0,0,0);
    UnstuckCooldown = UNSTUCK_COOLDOWN;
    return true;
}

// Newest own safe spot a bit away from here (the newest may be the very
// place we are stuck at); an older one if that place is blocked now.
function ToOwnSafeSpot()
{
    local int i, k;

    for (i = 1; i <= SafeCount; i++)
    {
        k = (SafeNext - i + SAFE_SPOTS) % SAFE_SPOTS;
        if (VSize(SafeLoc[k] - Player.Location) < UNSTUCK_MIN_DIST)
            continue;
        if (PlaceAt(SafeLoc[k], SafeRot[k]))
        {
            LogMsg("unstuck: back to a safe spot");
            if (Link != None)
                Link.SendTo(PROTO$"|UNSTUCK|0|"$MapName());
            return;
        }
    }
    ShowMsg(MsgUnstuckNone);
}

function ToPartnerSpot()
{
    if (PlaceAt(SpotBeside(PartnerSafeLoc, PartnerSafeRot), PartnerSafeRot) || PlaceAt(PartnerSafeLoc, PartnerSafeRot))
    {
        LogMsg("unstuck: to "$RemoteName);
        if (Link != None)
            Link.SendTo(PROTO$"|UNSTUCK|1|"$MapName());
        return;
    }
    ShowMsg(MsgUnstuckNone);
}

function OnSoloDeath()
{
    if (bConnected && Link != None)
        Link.SendTo(PROTO$"|DEATH|"$MapName());
}

function OnSaveBookTaken(SavePoint b)
{
    if (bConnected && Link != None && b != None)
        Link.SendTo(PROTO$"|SAVEBOOK|"$MapName()$"|"$string(b.Name));
}

function TakeSaveBook(string bookName)
{
    local SavePoint b;

    foreach AllActors(class'SavePoint', b)
        if (string(b.Name) ~= bookName)
        {
            b.TakenByPartner();
            LogMsg("save book "$bookName$" taken by "$RemoteName);
            return;
        }
}

function OnLocalSave()
{
    if (bConnected && Link != None)
        Link.SendTo(PROTO$"|SAVE|"$MapName());
}

// A save asked for (partner's save book, level start) waits until we walk
// normally: not in a cutscene, not unconscious, not waiting or getting up.
function SaveTick()
{
    if (!bSavePending || Player == None || InCutscene() || bDowned || PendingCut != None
        || Level.TimeSeconds < JustTraveledUntil || MyHudHealth(false) <= 0
        || !Player.IsInState('PlayerWalking'))
        return;
    bSavePending = false;
    bSaveFromPeer = true;
    Player.SaveGame();
    bSaveFromPeer = false;
    LogMsg("saved (shared save)");
}

// A spell touched the unconscious partner.
function SpellHitPuppet()
{
    if (!bReviveCharged || bReviveSent || !bRemoteDowned)
        return;
    bReviveCharged = false;
    ReviveCharge = 0;
    bReviveSent = true;
    ReviveSentAt = Level.TimeSeconds;
    Link.SendTo(PROTO$"|REVIVE");
    LogMsg("revived "$RemoteName);
    ShowMsg(MsgYouRevived, RemoteName);
}

// No incantation when casting at the unconscious partner.
function bool IsReviveCast()
{
    return bRemoteDowned && Puppet != None && Player != None && Player.SpellCursor != None
        && Player.SpellCursor.aCurrentTarget == Puppet;
}

// Woken by a cutscene: like a revive when reviving is on (the partner could
// have revived you anyway), more when it is off.
function float CutsceneWakeHealth()
{
    if (bAllowRevive)
        return REVIVE_HEALTH;
    return CUTSCENE_HEALTH;
}

// Still aiming at the unconscious partner (for the HUD).
function bool IsReviveAiming()
{
    return Level.TimeSeconds - ReviveSeenAt < 0.2;
}

function int RevivePercent()
{
    return Clamp(int(ReviveCharge * 100.0 / REVIVE_TIME), 0, 100);
}

// A free spot next to the local player (see SpotBeside).
function vector CutsceneSpot()
{
    return SpotBeside(Player.Location, Player.Rotation);
}

// A free spot next to a pawn at L facing R: right side, else left side,
// else behind (no wall in between). Same height convention as pawn
// Locations (and peer positions).
function vector SpotBeside(vector L, rotator R)
{
    local vector X, Y, Z, spot;
    local rotator yawOnly;
    local int i;

    yawOnly.Yaw = R.Yaw;
    GetAxes(yawOnly, X, Y, Z);
    for (i = 0; i < 3; i++)
    {
        if (i == 0)
            spot = L + Y * CUT_SIDE - X * CUT_BACK;
        else if (i == 1)
            spot = L - Y * CUT_SIDE - X * CUT_BACK;
        else
            spot = L - X * CUT_SIDE;
        if (FastTrace(spot, L))
            return spot;
    }
    return L;
}

function HidePuppet()
{
    if (Puppet != None)
        Puppet.bHidden = true;
}

// ---------------------------------------------------------------------------
// Tick
// ---------------------------------------------------------------------------

event Tick(float dt)
{
    SaveTick();
    WandSizeTick();
    if (Level.Pauser == "")
        CoolDown(dt);
    SafeSpotTick();
    UnstuckTick();
    CutWaitTick();
    CutsceneSyncTick();
    if (bConnected || bDowned)
        ReviveTick(dt);
    if (Puppet != None && Puppet.MirrorOf != None)
    {
        if (InCutscene())
            Puppet.MirrorPose(Player, CutsceneSpot());
        else
            Puppet.MirrorPose(None, vect(0,0,0));
    }

    // Skip votes belong to one cutscene: cleared when ours ends; a vote from
    // the partner that arrives before our cutscene starts waits 20 s.
    if (InCutscene())
        bWasInCutscene = true;
    else
    {
        if (bWasInCutscene)
        {
            bSkipLocal = false;
            bSkipRemote = false;
        }
        bWasInCutscene = false;
        if (bSkipRemote && Level.TimeSeconds - SkipRemoteAt > 20)
            bSkipRemote = false;
    }

    if (bChapterReload && Player != None && Level.TimeSeconds >= ChapterReloadAt)
    {
        bChapterReload = false;
        JustTraveledUntil = Level.TimeSeconds + TRAVEL_GUARD;
        Player.LoadLevel(CurrentMapFile()$".unr");
        return;
    }

    if (Link == None || Player == None)
        return;

    if (!bIsHost && !bHelloDone)
    {
        HelloAccum += dt;
        if (HelloAccum >= HELLO_RATE)
        {
            HelloAccum = 0.0;
            Link.SendTo(PROTO$"|HELLO|"$PlayerName$"|"$MyChar());
            DebugLog("sent HELLO");
        }
    }

    if (Link.bRemoteKnown)
    {
        SendAccum += dt;
        if (SendAccum >= SEND_RATE)
        {
            SendAccum = 0.0;
            SendState();
        }

        PingAccum += dt;
        if (PingAccum >= PING_RATE)
        {
            PingAccum = 0.0;
            PingSeq++;
            PingSentAt = Level.TimeSeconds;
            Link.SendTo(PROTO$"|PING|"$PingSeq);
        }
    }

    // Announce our map once per change: covers fresh connects (peer pulls the
    // late joiner onto his map) and arrivals after our own travel.
    if (bConnected && Caps(LastAnnouncedMap) != Caps(CurrentMapFile()))
    {
        LastAnnouncedMap = CurrentMapFile();
        Link.SendTo(PROTO$"|MAP|"$LastAnnouncedMap);
        DebugLog("announced map "$LastAnnouncedMap);
    }

    // rough packet-loss estimate vs expected 20 Hz peer stream
    StatsAccum += dt;
    if (StatsAccum >= 5.0)
    {
        ExpectedRecv += int(StatsAccum / SEND_RATE);
        if (ExpectedRecv > 0)
        {
            DroppedEst = ExpectedRecv - RecvCount;
            if (DroppedEst < 0)
                DroppedEst = 0;
            EstLossPct = (DroppedEst * 100) / ExpectedRecv;
            if (EstLossPct > 100)
                EstLossPct = 100;
        }
        StatsAccum = 0.0;
        DebugLog("tick host="$bIsHost$" conn="$bConnected$" sent="$SentCount$" recv="$RecvCount$" ping="$EstPingMs$" loss~"$EstLossPct$"%");
    }

    if (bConnected)
    {
        if (Level.TimeSeconds - LastRecvTime > DROP_TIMEOUT)
        {
            LogMsg("connection to "$RemoteName$" timed out");
            ShowMsg(MsgLost, RemoteName);
            bConnected = false;
            bHelloDone = false;
            HidePuppet();
            if (!bIsHost)
                HelloAccum = 0.0;
        }
        else if (Level.TimeSeconds - LastRecvTime > HIDE_TIMEOUT)
        {
            HidePuppet();
        }
    }
}

function SendState()
{
    local string s;
    local string chanAnim;
    local float chanRate;
    local int chanLoop;

    chanAnim = "None";
    chanRate = 1.0;
    chanLoop = 0;
    // After StopAiming the channel goes to stateIdle but AnimSequence may
    // still be CastAim - only sync while the channel is doing something.
    if (Player.HarryAnimChannel != None
        && !Player.HarryAnimChannel.IsInState('stateIdle')
        && Player.HarryAnimChannel.AnimSequence != '')
    {
        chanAnim = string(Player.HarryAnimChannel.AnimSequence);
        chanRate = Player.HarryAnimChannel.AnimRate;
        if (Player.HarryAnimChannel.bAnimLoop)
            chanLoop = 1;
    }

    s = PROTO$"|S|"$MapName()
        $"|"$Player.Location.X
        $"|"$Player.Location.Y
        $"|"$Player.Location.Z
        $"|"$Player.Rotation.Yaw
        $"|"$Player.Rotation.Pitch
        $"|"$Player.Velocity.X
        $"|"$Player.Velocity.Y
        $"|"$Player.Velocity.Z
        $"|"$Player.AnimSequence
        $"|"$Player.AnimRate
        $"|"$Player.Health
        $"|"$chanAnim
        $"|"$chanRate
        $"|"$chanLoop
        $"|"$MyHudHealth(false)
        $"|"$MyHudHealth(true)
        $"|"$DownedFlag();

    Link.SendTo(s);
    SentCount++;
}

function OnPreTravel()
{
    DisconnectLink();
    if (Puppet != None)
    {
        Puppet.Destroy();
        Puppet = None;
    }
}

event Destroyed()
{
    DisconnectLink();
    Super.Destroyed();
}

defaultproperties
{
    bAllowRevive=True
    bHidden=True
    bStasis=False
    bTickIgnoredWhenPaused=False
    bShowDebug=True
    RemoteRole=ROLE_None
}
