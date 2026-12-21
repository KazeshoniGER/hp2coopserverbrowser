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
const PROTO = "HPCOOP|ext5";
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
var config string FollowMaps;     // launcher: the maps of our own Maps folder a partner may take us to
var config bool bLoopbackOnly;   // launcher: accept co-op packets only from 127.0.0.1
var config string StartGState;
var config string StartSpells;
var bool bChapterReload;
var bool bRejoinLoad;    // HP2 Coop Launcher: back into a running game
var config bool bRejoinPlace;   // after that load: place us beside the host once (kept in the ini: a save load keeps it)
// Cutscene skip vote. Texts: from HP2Coop.<lang> (LoadTexts); {name} and
// {n} are replaced.
// Player-visible messages: the launcher writes them in its own language
// into HP2Coop.<lang> of this sandbox (HP2Coop.int is the engine fallback).
var string MsgWaiting, MsgConnected, MsgLost, MsgDisconnected;
var string MsgFollowing, MsgLumos, MsgPartnerHere, MsgPortFailed, MsgLeft;
// Our own package HP2CoopExt.u (see CoopExt). Transient: never saved, so a
// save game does not depend on it; it is loaded again after a load.
var transient CoopExt Ext;
var transient bool bExtMissing;
var string MsgVersion;   // partner has another version of the mod
var bool bVersionWarned;
// Host's lobby choice: may the partner revive you with a spell?
var config bool bAllowRevive;

// Unconscious / revive (co-op only)
const REVIVE_HEALTH = 0.3;    // share of max health after a revive / restart
const CUTSCENE_HEALTH = 0.5;  // ... when a cutscene wakes you and reviving is off
var bool bDowned;             // we are unconscious
var bool bRemoteDowned;       // the partner is unconscious
var bool bRemoteWandFX;       // sparks at the partner's wand tip (aiming)
// Shared saves (HP2CoopExt.CoopExtSave): the save we make now is the
// partner's, so it is not announced back (CoopHarry.SaveGame).
var bool bSaveFromPeer;
var bool bRelinkLocal;        // new level or loaded save: link the anims again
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
var int RecvCount;            // position messages (for the loss estimate)
var int HeardCount;           // messages of any kind
var int SentCount;
var int PingSeq;
var float PingSentAt;
var int EstPingMs;
var int EstLossPct;
var int ExpectedRecv;
var int DroppedEst;

var string LastAnnouncedMap;
var float JustTraveledUntil;
var string PendingFollowMap;
var float ReadyAt;             // level time when this map (or save) was ready   // a partner's map change, followed once the guard has passed
var float SayTokens, SayTokensAt;
var float SpellTokens;         // partner spells we still accept (refilled over time)
var float SpellTokensAt;
const FOLLOW_GUARD = 20.0;     // seconds on a map before a partner can take us on
const SPELL_RATE = 8.0;
const SPELL_BURST = 16.0;
const SAY_RATE = 1.0;
const SAY_BURST = 6.0;
const SPELL_REACH = 1500.0;    // a partner's spell starts near their figure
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
    MsgWaiting = Text("MsgWaiting");
    MsgConnected = Text("MsgConnected");
    MsgLost = Text("MsgLost");
    MsgDisconnected = Text("MsgDisconnected");
    MsgFollowing = Text("MsgFollowing");
    MsgLumos = Text("MsgLumos");
    MsgPartnerHere = Text("MsgPartnerHere");
    MsgPortFailed = Text("MsgPortFailed");
    MsgLeft = Text("MsgLeft");
    MsgVersion = Text("MsgVersion");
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
    // HP2 Coop Launcher: back into a running co-op game from our last
    // shared save, a moment after the start like a chapter start.
    if (gs == "LOADSAVE")
    {
        LogMsg("rejoin: loading the last shared save");
        bRejoinLoad = true;
        bRejoinPlace = true;
        SaveConfig();
        bChapterReload = true;
        ChapterReloadAt = Level.TimeSeconds + 0.5;
        return;
    }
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
    // the flying car (Extended Mod) stays the car, with its own sounds
    if (Player == None || Player.bIsGoyle || Player.IsA('FlyingCarHarry'))
        return;
    // Harry's shouts (spells, hits, jumps) are played without an explicit
    // pitch, so the actor's default sound pitch applies (64 = unchanged).
    if (GetExt() != None)
        Player.TransientSoundPitch = 64.0 * Ext.VoicePitch(MyChar());
    // Quidditch: the character's broom model (the walking model has no
    // broom moves)
    if (Player.IsA('BroomHarry'))
    {
        if (Ext != None && Ext.ApplyBroom(Player, MyChar()))
            LogMsg("flying as "$MyChar());
        return;
    }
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
// Lines (log, screen) a message from the partner causes: a few a second, a
// flood of them would fill the log and push out the real ones.
function bool MayPeerSay()
{
    SayTokens = FMin(SAY_BURST, SayTokens + (Level.TimeSeconds - SayTokensAt) * SAY_RATE);
    SayTokensAt = Level.TimeSeconds;
    if (SayTokens < 1)
        return false;
    SayTokens -= 1;
    return true;
}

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
    // readable in the middle of the screen (HP2CoopExt), else the console line
    if (GetExt() != None && Ext.ShowMessage(tmpl))
        return;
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
    // after a saved game is loaded the URL is the save file's path
    if (s == "" || InStr(s, ".USA") >= 0 || InStr(s, "\\") >= 0)
        s = MapName();
    return StrReplace(s, ".UNR", "");
}

// ---------------------------------------------------------------------------
// Session control
// ---------------------------------------------------------------------------

function OnPlayerReady()
{
    LogMsg("ready on map "$MapName());
    ReadyAt = Level.TimeSeconds;
    ResetSituation();
    bRelinkLocal = true;
    ApplyLocalCharacter();
    // (a save of this level is made by HP2CoopExt.CoopExtSave)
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
    bRemoteWandFX = false;
    bSaveFromPeer = false;
    if (Ext != None)
        Ext.LevelReset();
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
        Link.LastWords("BYE|");
    bSessionActive = false;
    SaveConfig();
    DisconnectLink();
    ShowMsg(MsgDisconnected);
}

function DisconnectLink()
{
    if (Link != None)
    {
        Link.LastWords();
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
    HeardCount = 0;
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

// The partner's game speaks another version of our protocol.
function OnOtherVersion(string line)
{
    if (bVersionWarned)
        return;
    bVersionWarned = true;
    LogMsg("partner speaks "$Left(line, 24)$", we speak "$PROTO);
    ShowMsg(MsgVersion);
}

// "L": from our own launcher, never from the partner (the launcher drops
// such packets on the way).
function OnLauncher(string line)
{
    local string parts[24];
    local int n;

    n = StrSplit(line, "|", parts);
    if (n >= 3 && GetExt() != None)
        Ext.PeerMessage(parts, n);
}

// One of the two games started over (new level, loaded save, or a message
// that never got through): what was under way is gone, the extension sends
// again what counts.
function OnLinkResync()
{
    // The host's map leads. A guest says its own again only if the message
    // was lost: said once more, an old map could pull the host back.
    if (bIsHost || Link.bMapLost)
        LastAnnouncedMap = "";
    Link.bMapLost = false;
    // where the partner is counts from its next position on
    RecvCount = 0;
    ExpectedRecv = 0;
    if (GetExt() != None)
        Ext.LinkReset();
}

// The partner is there (again). What was lost while it was away goes out now.
function PartnerBack()
{
    if (bConnected)
        return;
    bConnected = true;
    OnLinkResync();
}

// The partner's map, in every packet: known before the first message.
function OnPeerMap(string s)
{
    s = Left(s, 64);   // only compared and shown
    if (s != "" && s != RemoteMap)
        RemoteMap = s;
}

// Room in the queue of reliable messages for what can wait.
function bool LinkHasRoom()
{
    return Link != None && Link.NumOut < Link.OUT_SLOTS / 2;
}

function OnLinkBroken()
{
    LogMsg("connection to "$RemoteName$" does not get through");
    DropPartner();
}

function DropPartner()
{
    ShowMsg(MsgLost, RemoteName);
    bConnected = false;
    bHelloDone = false;
    HidePuppet();
    if (!bIsHost)
        HelloAccum = 0.0;
}

// Kinds that cost our game a search through all actors, a file write or a
// new model, or an answer that must arrive: the link takes only so many a
// second from the partner, more than play needs.
function bool IsCostly(string kind)
{
    return Left(kind, 3) == "CUT" || Left(kind, 4) == "SKIP" || Left(kind, 4) == "SAVE"
        || Left(kind, 5) == "HELLO" || kind == "PICK" || kind == "LTRIG" || kind == "DEATH"
        || (Left(kind, 2) == "RJ" && kind != "RJALIVE");
}

// Messages that may come outside the reliable channels.
function bool IsLoose(string kind)
{
    return kind == "S" || kind == "PING" || kind == "PONG" || Left(kind, 5) == "HELLO" || kind == "BYE"
        || kind == "CHK" || kind == "CHN" || kind == "CHG" || StreamFields(kind) > 0;
}

function PartnerLeft()
{
    Link.RetirePeer();
    if (!bConnected)
        return;
    LogMsg(RemoteName$" left the game");
    ShowMsg(MsgLeft, RemoteName);
    bConnected = false;
    bHelloDone = false;
    HidePuppet();
    if (!bIsHost)
        HelloAccum = 0.0;
}

// One message from the partner: reliable or loose; bOurs: sent to this
// level of ours (else only a greeting counts). Every field is checked where
// it is used.
function OnMessage(string Text, bool bReliable, bool bOurs)
{
    local string parts[24];
    local int n;
    local int seq;
    local float ms;
    local vector sloc, soff;
    local rotator srot;

    // (the fields start at parts[2])
    n = StrSplit(PROTO$"|"$Text, "|", parts);
    if (n < 3 || parts[2] == "L" || IsLoose(parts[2]) == bReliable)
        return;
    if (!bOurs && Left(parts[2], 5) != "HELLO")
        return;

    if (parts[2] == "BYE")   // no sign of life
    {
        PartnerLeft();
        if (GetExt() != None)
            Ext.PeerMessage(parts, n);
        return;
    }
    LastRecvTime = Level.TimeSeconds;
    HeardCount++;
    if (bOurs && !bConnected)
    {
        LogMsg("the partner's game is there");
        PartnerBack();
    }

    if (parts[2] == "HELLO")
    {
        if (n >= 4)
            RemoteName = CleanName(parts[3]);
        if (n >= 5)
            SetRemoteChar(parts[4]);
        PartnerBack();
        if (!bHelloDone)
        {
            bHelloDone = true;
            LogMsg(RemoteName$" joined the game");
            ShowMsg(MsgConnected, RemoteName);
        }
        SendStream("HELLO", "HELLOACK|"$PlayerName$"|"$MyChar());
    }
    else if (parts[2] == "HELLOACK")
    {
        if (n >= 4)
            RemoteName = CleanName(parts[3]);
        if (n >= 5)
            SetRemoteChar(parts[4]);
        PartnerBack();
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
            SendStream("PONG", "PONG|"$int(parts[3]));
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
        RecvCount++;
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
        if (bRemoteDowned != (n >= 21 && parts[20] == "1") && MayPeerSay())
            LogMsg(RemoteName$" unconscious: "$(n >= 21 && parts[20] == "1"));
        bRemoteDowned = (n >= 21 && parts[20] == "1");
        bRemoteWandFX = (n >= 22 && parts[21] == "1");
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
    // anything else: the extension's messages (it checks every field)
    else if (GetExt() != None)
        Ext.PeerMessage(parts, n);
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
// HP2 Coop Launcher: also sent by HP2CoopExt while our game is paused
// waiting for the partner's first join.
function SendHello()
{
    if (Link == None || bIsHost || bHelloDone)
        return;
    SendStream("HELLO", "HELLO|"$PlayerName$"|"$MyChar());
    DebugLog("sent HELLO");
}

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
// Wall-clock seconds (local time; survives loading a level or save).
function int WallSeconds()
{
    return ((Level.Day * 24 + Level.Hour) * 60 + Level.Minute) * 60 + Level.Second;
}

// At least secs since then (a clock going back counts as passed).
function bool WallPassed(int since, int secs)
{
    local int d;

    d = WallSeconds() - since;
    return d < 0 || d >= secs;
}

// A number from the partner: digits, a point and a minus, nothing else (the
// engine also reads "nan" and "inf" as numbers).
static function float PeerFloat(string s, float lim)
{
    local int i, c;

    if (Len(s) > 24)
        return 0;
    for (i = 0; i < Len(s); i++)
    {
        c = Asc(Mid(s, i, 1));
        if ((c < 48 || c > 57) && c != 46 && (c != 45 || i > 0))
            return 0;
    }
    return FClamp(float(s), -lim, lim);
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

function FollowPeerMap(string peerMap)
{
    if (!SafeMapName(peerMap))
        return;
    if (Caps(peerMap) == Caps(CurrentMapFile()))
    {
        PendingFollowMap = "";
        return;
    }
    // only maps of our own game the launcher listed (no start or menu map)
    if (InStr(","$Caps(FollowMaps)$",", ","$Caps(peerMap)$",") < 0)
    {
        if (MayPeerSay())
            LogMsg("ignoring map "$peerMap$" from "$RemoteName$" (not one of ours)");
        return;
    }
    // at most one map change per FOLLOW_GUARD: a partner cannot throw us
    // from map to map (followed later, see FollowTick)
    if (Level.TimeSeconds - ReadyAt < FOLLOW_GUARD)
    {
        PendingFollowMap = peerMap;
        return;
    }
    // Anti ping-pong: right after our own travel the host keeps his map.
    if (bIsHost && Level.TimeSeconds < JustTraveledUntil)
    {
        DebugLog("ignoring MAP "$peerMap$" (just traveled, host priority)");
        return;
    }
    PendingFollowMap = "";
    LogMsg("following "$RemoteName$" to map "$peerMap);
    ShowMsg(MsgFollowing, RemoteName, peerMap);
    if (Player != None)
        Player.LoadLevel(peerMap$".unr");
}

// A partner's map change that came too early on this map.
function FollowTick()
{
    if (PendingFollowMap != "" && bConnected && Level.TimeSeconds - ReadyAt >= FOLLOW_GUARD)
        FollowPeerMap(PendingFollowMap);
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
    SendPeer("SP|"$string(s.Class)
        $"|"$s.Location.X$"|"$s.Location.Y$"|"$s.Location.Z
        $"|"$s.Rotation.Pitch$"|"$s.Rotation.Yaw
        $"|"$s.SpellCharge
        $"|"$tname
        $"|"$s.TargetOffset.X$"|"$s.TargetOffset.Y$"|"$s.TargetOffset.Z);
    SentCount++;
}

// The spells a player can cast. Never a name from the partner: the monsters'
// spells (fire, webs, acid) would hurt us.
static function class<baseSpell> PlayerSpell(string s)
{
    switch (Caps(s))
    {
        case "HGAME.SPELLFLIPENDO":          return class'spellFlipendo';
        case "HGAME.SPELLLUMOS":             return class'spellLumos';
        case "HGAME.SPELLALOHOMORA":         return class'spellAlohomora';
        case "HGAME.SPELLSKURGE":            return class'spellSkurge';
        case "HGAME.SPELLRICTUSEMPRA":       return class'spellRictusempra';
        case "HGAME.SPELLDIFFINDO":          return class'spellDiffindo';
        case "HGAME.SPELLSPONGIFY":          return class'spellSpongify';
        case "HGAME.SPELLDUELRICTUSEMPRA":   return class'spellDuelRictusempra';
        case "HGAME.SPELLDUELMIMBLEWIMBLE":  return class'spellDuelMimblewimble';
        case "HGAME.SPELLDUELEXPELLIARMUS":  return class'spellDuelExpelliarmus';
        case "HGAME.SPELLSWORDFIRE":         return class'spellSwordFire';
    }
    return None;
}

function ApplyRemoteSpell(string clsPath, vector loc, rotator rrot, float charge, string targetName, vector off)
{
    local class<baseSpell> c;
    local baseSpell s;
    local Actor t;
    local Actor own;

    c = PlayerSpell(clsPath);
    if (Player == None || c == None || RemoteMap != MapName())
        return;
    // not while we play a duel alone (the partner only watches)
    if (GetExt() != None && !GetExt().AllowPeerSpell())
        return;
    // at most SPELL_RATE a second (a flood would bring our game down)
    SpellTokens = FMin(SPELL_BURST, SpellTokens + (Level.TimeSeconds - SpellTokensAt) * SPELL_RATE);
    SpellTokensAt = Level.TimeSeconds;
    if (SpellTokens < 1)
        return;
    SpellTokens -= 1;
    // only from near the partner's figure
    if (VSize(loc - RLoc) > SPELL_REACH)
        return;
    t = FindActorByName(targetName);
    if (t == Player)   // never aimed at our own figure
        t = None;
    own = Player;
    if (Puppet != None && !Puppet.bHidden)
        own = Puppet;
    bApplyingRemote = true;
    s = Spawn(c, own, , loc, rrot);
    if (s != None)
    {
        s.Instigator = Pawn(own);
        if (GetExt() != None)
            s.InitSpell(own, t, off, charge, GetExt().RemoteSpellWand());
        else
            s.InitSpell(own, t, off, charge);
    }
    bApplyingRemote = false;
}

function BroadcastPickup(HProp p)
{
    if (Link == None || !Link.bRemoteKnown)
        return;
    // HP2 Coop Launcher: a thrown-out item is sent by the extension
    if (GetExt() != None && Ext.OwnPickup(p))
        return;
    SendPeer("PICK|"$string(p.Name)$"|"$string(p.Class)
        $"|"$p.Location.X$"|"$p.Location.Y$"|"$p.Location.Z);
}

function ApplyRemotePickup(string aname, string clsPath, vector loc)
{
    local HProp p;
    local HProp best;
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
        best = None;
        bestd = 300.0;
        foreach RadiusActors(class'HProp', p, 300.0, loc)
        {
            if (!p.bPickupOnTouch || p.IsInState('PickupProp') || p.bHidden)
                continue;
            // HP2 Coop Launcher: a thrown-out item has its own sync
            if (GetExt() != None && Ext.SharedPickup(p))
                continue;
            if (string(p.Class) != clsPath)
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
    SendPeer("LTRIG|"$trigName);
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
    if (RemoteMap != MapName() || (GetExt() != None && GetExt().HidePartner()))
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
    Puppet.SetWandFX(bRemoteWandFX);
}

// The sparks the game shows at the wand tip while aiming (holding the
// mouse button), so the partner sees them too.
function string WandFXFlag()
{
    local baseWand w;

    w = baseWand(Player.Weapon);
    if (w != None && !w.bUsingSword && w.fxChargeParticles != None
        && w.fxChargeParticles.bEmit && !w.fxChargeParticles.bDeleteMe)
        return "1";
    return "0";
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

// Unconscious instead of dead only with a partner on the same map, and only
// with HP2CoopExt (it does the reviving).
function bool CanGoDown()
{
    return bConnected && Link != None && RemoteMap == MapName() && GetExt() != None
        && Puppet != None && !Puppet.bHidden;
}

function OnDowned()
{
    bDowned = true;
    LogMsg("unconscious (health "$MyHudHealth(false)$"/"$MyHudHealth(true)$"), waiting for "$RemoteName);
}

// Waking in cutscenes, "both unconscious" and reviving: HP2CoopExt.
function ReviveTick(float dt)
{
    if (GetExt() != None)
        Ext.ReviveTick(dt);
}

// To our own launcher (HP2 Coop Launcher), through the game's link.
function SendLauncher(string body)
{
    if (Link != None)
        Link.SendRaw(PROTO$"|L|"$body);
}

// The partner plays this map with us right now (and nothing like a duel
// keeps him apart): the world is shared.
function bool PartnerOnMap()
{
    return bConnected && Link != None && RemoteMap == MapName()
        && Level.TimeSeconds - LastRecvTime < 2.0;
}

// The newest value under a key counts (see CoopLink).
function SendStream(string key, string body)
{
    if (Link != None)
        Link.SendStream(key, body);
}

// The kinds of messages that are streams, with the number of fields that
// make up their key (0: the message is not a stream).
function int StreamFields(string kind)
{
    switch (kind)
    {
      case "MFH":
      case "MFS":
      case "MQH":
      case "MQS":
      case "MOP":
      case "MQA":
      case "RJALIVE":
        return 1;
      case "EN":
        return 2;
    }
    return 0;
}

function int ChannelOf(string kind)
{
    if (Left(kind, 3) == "CUT" || Left(kind, 4) == "SKIP")
        return Link.CH_SCENE;
    switch (kind)
    {
      case "MV":
      case "EO":
      case "ED":
      case "EP":
      case "GA":
      case "GB":
      case "GP":
      case "GL":
      case "SP":
      case "PICK":
      case "LTRIG":
      case "WW":
        return Link.CH_WORLD;
    }
    return Link.CH_SESSION;
}

// Sends one message to the partner: a stream or a reliable one, by its kind.
function SendPeer(string body)
{
    local int i, k, at;
    local string kind;

    if (!bConnected || Link == None)
        return;
    SentCount++;
    i = InStr(body, "|");
    if (i < 0)
    {
        kind = body;
        body = body$"|";
    }
    else
        kind = Left(body, i);
    k = StreamFields(kind);
    if (k == 0)
    {
        Link.SendReliable(ChannelOf(kind), body);
        return;
    }
    // key: the first k fields
    while (k > 0)
    {
        i = InStr(Mid(body, at), "|");
        if (i < 0)
        {
            at = Len(body) + 1;
            break;
        }
        at += i + 1;
        k--;
    }
    Link.SendStream(Left(body, at - 1), body);
}

// ---- shared saves and cutscenes: HP2CoopExt (CoopExtSave, CoopExtCutscene)

// Died for real (e.g. in a boss fight): the partner loads the save too.
function OnSoloDeath()
{
    if (GetExt() != None)
        Ext.OnSoloDeath();
}

function OnSaveBookTaken(SavePoint b)
{
    if (GetExt() != None && b != None)
        Ext.OnSaveBookTaken(b);
}

function OnLocalSave()
{
    if (GetExt() != None)
        Ext.OnLocalSave();
}

// Called by every cutscene before it plays. True: held, we wait for the
// partner.
function bool HoldCutscene(CutScene c)
{
    return GetExt() != None && Ext.HoldCutscene(c);
}

// A cutscene is about to take our figure while we are unconscious.
function WakeForCapture()
{
    if (GetExt() != None)
        Ext.WakeForCapture();
}

// A cutscene of ours is held: we wait (frozen) for the partner.
function bool CutsceneHeld()
{
    return GetExt() != None && Ext.CutsceneHeld();
}

// A spell touched the unconscious partner (CoopPuppet / CoopHarry).
function SpellHitPuppet()
{
    if (GetExt() != None)
        Ext.SpellHitPuppet();
}

// No incantation when casting at the unconscious partner.
function bool IsReviveCast()
{
    return GetExt() != None && Ext.IsReviveCast();
}

// Health share after a revive by the partner.
function float ReviveHealth()
{
    return REVIVE_HEALTH;
}

// Woken by a cutscene: like a revive when reviving is on (the partner could
// have revived you anyway), more when it is off.
function float CutsceneWakeHealth()
{
    if (bAllowRevive)
        return REVIVE_HEALTH;
    return CUTSCENE_HEALTH;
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
    // the partner's messages, then ours of the last frame
    if (Link != None)
        Link.Pump(dt);
    // paused: we tick only so the extension sees the partner come back
    if (Level.Pauser != "")
    {
        if (GetExt() != None)
            Ext.PausedTick(dt);
        return;
    }
    WandSizeTick();
    if (GetExt() != None)
        Ext.Tick(dt);
    if (bConnected || bDowned)
        ReviveTick(dt);
    if (Puppet != None && Puppet.MirrorOf != None)
    {
        if (InCutscene())
            Puppet.MirrorPose(Player, CutsceneSpot());
        else
            Puppet.MirrorPose(None, vect(0,0,0));
    }

    if (bChapterReload && Player != None && Level.TimeSeconds >= ChapterReloadAt)
    {
        bChapterReload = false;
        JustTraveledUntil = Level.TimeSeconds + TRAVEL_GUARD;
        if (bRejoinLoad)
        {
            bRejoinLoad = false;
            Player.ConsoleCommand("LoadGame 0");
            return;
        }
        Player.LoadLevel(CurrentMapFile()$".unr");
        return;
    }

    if (Link == None || Player == None)
        return;

    FollowTick();

    if (!bIsHost && !bHelloDone)
    {
        HelloAccum += dt;
        if (HelloAccum >= HELLO_RATE)
        {
            HelloAccum = 0.0;
            SendHello();
        }
    }

    if (Link.bRemoteKnown)
    {
        SendAccum += dt;
        if (SendAccum >= SEND_RATE)
        {
            // (keeps the rest: else a slow game would send too seldom)
            SendAccum = FMin(SendAccum - SEND_RATE, SEND_RATE);
            SendState();
        }

        PingAccum += dt;
        if (PingAccum >= PING_RATE)
        {
            PingAccum = 0.0;
            PingSeq++;
            PingSentAt = Level.TimeSeconds;
            SendStream("PING", "PING|"$PingSeq);
        }
    }

    // Announce our map once per change: covers fresh connects (peer pulls the
    // late joiner onto his map) and arrivals after our own travel.
    if (bConnected && Caps(LastAnnouncedMap) != Caps(CurrentMapFile()))
    {
        LastAnnouncedMap = CurrentMapFile();
        SendPeer("MAP|"$LastAnnouncedMap);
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
        DebugLog("tick host="$bIsHost$" conn="$bConnected$" sent="$SentCount$" recv="$RecvCount$" ping="$EstPingMs$" loss~"$EstLossPct$"% "$Link.Stats());
    }

    if (bConnected)
    {
        if (Level.TimeSeconds - LastRecvTime > DROP_TIMEOUT)
        {
            LogMsg("connection to "$RemoteName$" timed out");
            DropPartner();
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

    s = "S|"$MapName()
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
        $"|"$DownedFlag()
        $"|"$WandFXFlag();

    SendStream("S", s);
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
    if (Ext != None)
        Ext.LevelReset();   // clears its actor references
    Ext = None;
    DisconnectLink();
    Super.Destroyed();
}

defaultproperties
{
    bAllowRevive=True
    bHidden=True
    bStasis=False
    bTickIgnoredWhenPaused=False
    bAlwaysTick=True
    bShowDebug=True
    RemoteRole=ROLE_None
}
