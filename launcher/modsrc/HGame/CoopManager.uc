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

const PROTO = "HPCOOP|1";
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
// HP2 Coop Launcher: character ids, see CoopCharacters.
var config string Character;
var config string RemoteCharacter;
// HP2 Coop Launcher: chapter start. Applied once (then cleared): set the
// game state and spells, then reload the map so the level is screened for
// that state (CurrentGameState and the spell book are travel variables).
var config bool bLoopbackOnly;   // launcher: accept co-op packets only from 127.0.0.1
var config string StartGState;
var config string StartSpells;
var bool bChapterReload;
var CoopWandProp WandProp;
// Cutscene skip vote. Texts come from the launcher (its language);
// {name} and {n} are replaced.
var config string SkipVoteText;
var config string SkipHintText;
// Player-visible messages in the launcher language (written by the launcher).
var config string MsgWaiting, MsgConnected, MsgLost, MsgDisconnected;
var config string MsgFollowing, MsgLumos, MsgPartnerHere, MsgPortFailed, MsgLeft;
var config string DownSelfText, DownPartnerText, ReviveText, MsgRevivedYou, MsgYouRevived, MsgBothDown;
var config string DownSelfWaitText, DownPartnerWaitText;
// Host's lobby choice: may the partner revive you with a spell?
var config bool bAllowRevive;
var bool bSkipLocal, bSkipRemote;
var float SkipRemoteAt;
var bool bWasInCutscene;

// Unconscious / revive (co-op only)
const REVIVE_TIME = 2.0;      // seconds the partner must hold a spell on you
const REVIVE_HEALTH = 0.3;    // share of max health after a revive / restart
const CUTSCENE_HEALTH = 0.5;  // share of max health when a cutscene wakes you
var bool bDowned;             // we are unconscious
var bool bRemoteDowned;       // the partner is unconscious
var float ReviveCharge;       // how long we have held a spell on the partner
var float ReviveSeenAt;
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

function InitCoop(harry p)
{
    Player = p;
    if (PlayerName == "")
        PlayerName = "Harry";
    if (HarryMesh == None)
        HarryMesh = Mesh(DynamicLoadObject("HPModels.skharryMesh", class'Mesh'));
    if (RemoteChar == "")
        RemoteChar = class'CoopCharacters'.static.Sanitize(RemoteCharacter);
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
    return class'CoopCharacters'.static.Sanitize(Character);
}

function ApplyLocalCharacter()
{
    if (Player == None || Player.bIsGoyle)
        return;
    // Harry's shouts (spells, hits, jumps) are played without an explicit
    // pitch, so the actor's default sound pitch applies (64 = unchanged).
    Player.TransientSoundPitch = 64.0 * class'CoopCharacterList'.static.VoicePitch(MyChar());
    if (class'CoopCharacters'.static.Apply(Player, MyChar(), HarryMesh))
    {
        LogMsg("playing as "$MyChar());
        // The upper-body channel (cast, aim, hit, throw, pickup...) was made
        // for the old model: rebuild it on the new one.
        Player.CoopRebindAnimChannel();
    }
}

function ApplyRemoteCharacter()
{
    if (Puppet != None)
        Puppet.CharId = RemoteChar;
    if (Puppet != None && class'CoopCharacters'.static.Apply(Puppet, RemoteChar, HarryMesh))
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
    ApplyLocalCharacter();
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
    id = class'CoopCharacters'.static.Sanitize(id);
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
        return;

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
        // beside your own character, doing exactly what it does.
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
    LogMsg("unconscious, waiting for "$RemoteName);
}

function ReviveTick(float dt)
{
    // A cutscene always wakes you up (50 % health).
    if (bDowned && InCutscene() && Player != None && RestartAt == 0)
    {
        bDowned = false;
        Player.CoopWakeForCutscene(CUTSCENE_HEALTH);
        LogMsg("woke up for the cutscene");
    }
    if (bDowned)
    {
        // Both unconscious, or the partner is gone: restart the level
        // (last checkpoint) instead of loading a save game.
        if (RestartAt == 0 && (bRemoteDowned || !bConnected || RemoteMap != MapName()))
        {
            RestartAt = Level.TimeSeconds + 2.5;
            ShowMsg(MsgBothDown);
        }
        if (RestartAt > 0 && Level.TimeSeconds >= RestartAt && Player != None)
        {
            RestartAt = -1;
            Player.SetHealth(Max(Player.iMinHealthAfterDeath, int(float(MyHudHealth(true)) * REVIVE_HEALTH)));
            Player.ConsoleCommand("RestartLevel");
        }
        return;
    }
    if (!bRemoteDowned)
    {
        ReviveCharge = 0;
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
    // Holding a spell locked on the unconscious partner charges the revive.
    if (bAllowRevive && Player != None && Puppet != None && Player.SpellCursor != None
        && Player.SpellCursor.aCurrentTarget == Puppet)
    {
        ReviveCharge += dt;
        ReviveSeenAt = Level.TimeSeconds;
        if (ReviveCharge >= REVIVE_TIME)
        {
            bReviveSent = true;
            ReviveSentAt = Level.TimeSeconds;
            Link.SendTo(PROTO$"|REVIVE");
            LogMsg("revived "$RemoteName);
            ShowMsg(MsgYouRevived, RemoteName);
        }
    }
    else if (Level.TimeSeconds - ReviveSeenAt > 0.3)
        ReviveCharge = 0;
}

function int RevivePercent()
{
    return Clamp(int(ReviveCharge * 100.0 / REVIVE_TIME), 0, 100);
}

// A free spot next to the local player: right side, else left side, else
// behind (no wall in between). Same height convention as peer positions
// (the player's own Location, like the peer sends it).
function vector CutsceneSpot()
{
    local vector X, Y, Z, spot;
    local rotator yawOnly;
    local int i;

    yawOnly.Yaw = Player.Rotation.Yaw;
    GetAxes(yawOnly, X, Y, Z);
    for (i = 0; i < 3; i++)
    {
        if (i == 0)
            spot = Player.Location + Y * CUT_SIDE - X * CUT_BACK;
        else if (i == 1)
            spot = Player.Location - Y * CUT_SIDE - X * CUT_BACK;
        else
            spot = Player.Location - X * CUT_SIDE;
        if (FastTrace(spot, Player.Location))
            return spot;
    }
    return Player.Location;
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
    if (bConnected || bDowned)
        ReviveTick(dt);
    WandProp = class'CoopCharacters'.static.UpdateWandProp(Player, WandProp, MyChar(), true, InCutscene());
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
    if (WandProp != None)
        WandProp.Destroy();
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
