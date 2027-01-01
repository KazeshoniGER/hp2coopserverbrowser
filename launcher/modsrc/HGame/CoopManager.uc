//================================================================================
// CoopManager - heart of the co-op mod.
// One instance per level (spawned by CoopHarry.TravelPostAccept).
// Sends the local harry state over UDP at 20 Hz and drives the CoopPuppet
// that represents the remote player.
//
// Text protocol over UDP ("|" delimited):
//   HPCOOP|1|HELLO|name|character|voice (character, voice: HP2 Coop Launcher)
//   HPCOOP|1|HELLOACK|name|character
//   HPCOOP|1|PING|seq                      latency probe
//   HPCOOP|1|PONG|seq                      latency reply
//   HPCOOP|1|S|map|x|y|z|yaw|pitch|vx|vy|vz|anim|rate|hp
//   HPCOOP|1|MAP|map                       the host's map; the guest follows
//   HPCOOP|1|SP|number|x|y|z|pitch|yaw|charge|target|ox|oy|oz   spell projectile
//   HPCOOP|1|PICK|name|kind|x|y|z          prop picked up (beans/cards/frogs)
//   HPCOOP|1|LTRIG|triggerName             lumos trigger fired
//   HPCOOP|1|BYE
//================================================================================

class CoopManager extends Actor
  config(HP2Coop);

// Every packet starts with the version of the mod (the plain co-op mod says
// "HPCOOP|1"). It is raised with every release, a test checks it: different
// versions do not talk to each other, and the players see MsgVersion instead
// of half of the things working.
const PROTO = "HPCOOP|0.1.24";
const VERSION_EVERY = 20.0;
const SEND_RATE = 0.05;
const HELLO_RATE = 1.0;
// Partner placement during cutscenes (units beside / behind your character).
const CUT_SIDE = 55.0;
const CUT_BACK = 12.0;
const PING_RATE = 2.0;
const HIDE_TIMEOUT = 3.0;
const DROP_TIMEOUT = 10.0;
const AFTER_PAUSE = 1.0;      // no save or map change this soon after a pause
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
// Launcher: half tones above or below the character's own voice, and whether
// Harry's sounds are there in it (packages CoopVoiceMe, CoopVoiceMate).
var config int Voice, RemoteVoice;
var config bool bVoiceMe, bVoiceMate;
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
var float VersionWarnAt;
// Host's lobby choice: may the partner revive you with a spell?
var config bool bAllowRevive;
var bool bCrushed;            // unconscious since a door or a wall came down on us

// Unconscious / revive (co-op only)
const REVIVE_HEALTH = 0.3;    // share of max health after a revive / restart
const CUTSCENE_HEALTH = 0.5;  // ... when a cutscene wakes you and reviving is off
var bool bDowned;             // we are unconscious
var bool bRemoteDowned;       // the partner is unconscious
var float WandFXAt, CharAt;    // when the partner's sparks and model may change again
var int HeldLast;
var float HeldTickAt;
var string HeldPicks[16];      // host: see HoldPick
var int HeldJumps[16];
var byte HeldStory[16], HeldFar[16];
var float HeldAt[16];
var bool bRemoteWandFX;       // sparks at the partner's wand tip (aiming)
// Shared saves (HP2CoopExt.CoopExtSave): the save we make now is the
// partner's, so it is not announced back (CoopHarry.SaveGame).
var bool bSaveFromPeer;
var bool bReleased;           // this load or map change is the host's go (CatchCommand)
var bool bRelinkLocal;        // new level or loaded save: link the anims again
var float ChapterReloadAt;

var harry Player;
var CoopLink Link;
var CoopLink LeavingLink;    // says good-bye some more times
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
var float PausedAt;           // the game stood still last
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
var string PendingFollowMap;   // the host's map change, followed once the guard has passed (FollowTick)
var bool bFollowAsked;         // ... we asked for this map ourselves
var int FollowState;           // ... the story there: number of the game state + 1, 0: not known
var float ReadyAt;             // level time when this map (or save) was ready
var int LeftAt;                // wall clock when we let go of the partner for another level, 0: we have not
const LEAVE_WAIT = 5;          // ... it is there long before that
const JUST_READY = 2.0;        // so soon after a load the game cannot take another one
const FOLLOW_SOON = 3.0;       // seconds on a map before we follow: just after a load the companions are not all there yet
var float SayTokens, SayTokensAt;
var float SpellTokens;         // partner spells we still accept (refilled over time)
var float SpellTokensAt;
const FOLLOW_GUARD = 20.0;     // ... if the partner takes us on again and again
const SPELL_RATE = 8.0;
const SPELL_BURST = 16.0;
const SAY_RATE = 1.0;
const SAY_BURST = 6.0;
const SPELL_REACH = 1500.0;    // a partner's spell starts near their figure
const PICKUP_REACH = 800.0;    // ... and what they pick up is near it
const HELD_PICK_MAX = 10.0;   // so long a pickup waits for the partner to be there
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
var int PeerVoice;     // what the partner's game says; RemoteVoice: what CoopVoiceMate was made for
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
    {
        RemoteChar = SanitizeChar(RemoteCharacter);
        PeerVoice = RemoteVoice;
    }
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
    // (the display alone may still say so after a load, with nobody held)
    return Player != None && Player.bIsCaptured && HPHud(Player.myHUD) != None && HPHud(Player.myHUD).bCutSceneMode;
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

// The sound of Harry's called id ("ouch1") as our figure says it, or as the
// partner's does. None: it is not there.
function Sound VoiceSound(string id, bool bMate)
{
    if (id == "" || !HasVoice(bMate))
        return None;
    if (bMate)
        return Sound(DynamicLoadObject("CoopVoiceMate."$id, class'Sound', True));
    return Sound(DynamicLoadObject("CoopVoiceMe."$id, class'Sound', True));
}

function bool HasVoice(bool bMate)
{
    if (bMate)
        return bVoiceMate && PeerVoice == RemoteVoice && RemoteChar == SanitizeChar(RemoteCharacter);
    return bVoiceMe;
}

// Without those sounds the engine changes the speed instead.
function float EnginePitch(bool bMate)
{
    if (GetExt() == None || HasVoice(bMate))
        return 1.0;
    if (bMate)
        return Ext.VoicePitch(RemoteChar) * 2.0 ** (Clamp(PeerVoice, -6, 6) / 12.0);
    return Ext.VoicePitch(MyChar()) * 2.0 ** (Clamp(Voice, -6, 6) / 12.0);
}

function ApplyLocalCharacter()
{
    // the flying car (Extended Mod) stays the car, with its own sounds
    if (Player == None || Player.bIsGoyle || Player.IsA('FlyingCarHarry'))
        return;
    // Harry's shouts (spells, hits, jumps) are played without an explicit
    // pitch, so the actor's default sound pitch applies (64 = unchanged).
    if (GetExt() != None)
        Player.TransientSoundPitch = 64.0 * EnginePitch(false);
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

// What players read for a map: its place in the story, or a custom map's own
// name.
function string MapText(string mp)
{
    local string s;

    if (InStr(mp, ".") >= 0)
        mp = Left(mp, InStr(mp, "."));
    s = Text("Map_"$mp);
    if (s == "")
        return mp;
    return "'"$s$"'";
}

// Player-visible message from a localized template. The map is inserted
// before the name, so a name can never add placeholders.
function ShowMsg(string tmpl, optional string nm, optional string mp)
{
    if (tmpl == "")
        return;
    if (mp != "")
        tmpl = StrReplace(tmpl, "{map}", MapText(mp));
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

// The map we are on, as its file is called (caps, no ".unr"). Read from the
// level itself: the URL still names the old map while a new one starts, and
// after a loaded save it is the save file's path.
function string MapName()
{
    local string s;

    s = Caps(string(Level));
    return Left(s, InStr(s, "."));
}

// ---------------------------------------------------------------------------
// Session control
// ---------------------------------------------------------------------------

function OnPlayerReady()
{
    LogMsg("ready on map "$MapName());
    ReadyAt = Level.TimeSeconds;
    LeftAt = 0;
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
    local CoopLink l;

    l = Link;
    if (l != None)
        l.LastWords("BYE|");
    Link = None;
    bSessionActive = false;
    SaveConfig();
    DisconnectLink();
    if (l != None)
        l.Leave();
    LeavingLink = l;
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
    if (LeavingLink != None)
        LeavingLink.Destroy();
    LeavingLink = None;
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
    RemoteChar = id;   // (Tick has the figure take it)
}

// The partner's game speaks another version of our protocol.
function OnOtherVersion(string line)
{
    if (Level.TimeSeconds < VersionWarnAt)
        return;
    VersionWarnAt = Level.TimeSeconds + VERSION_EVERY;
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
        || Left(kind, 5) == "HELLO" || kind == "PICK" || kind == "LTRIG" || kind == "SPELLS" || kind == "GATE" || kind == "BK"
        || kind == "GX" || kind == "GI" || kind == "GN" || kind == "GS"
        || Left(kind, 2) == "HQ" || Left(kind, 2) == "PG"
        || (Left(kind, 2) == "RJ" && kind != "RJALIVE");
}

// Spells and enemies' shots of the moment. While our game stands still they
// would pile up (nothing ends then), and nobody would see them fly.
function bool ShowsOnly(string kind)
{
    return kind == "SP" || kind == "EP" || kind == "MSP" || kind == "MRF" || kind == "MHT" || kind == "MBB";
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
    if (MayPeerSay())
    {
        LogMsg(RemoteName$" left the game");
        ShowMsg(MsgLeft, RemoteName);
    }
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
    local int n, k;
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
    if (Level.Pauser != "" && ShowsOnly(parts[2]))
        return;
    if (bOurs && !bConnected)
    {
        if (MayPeerSay())
            LogMsg("the partner's game is there");
        PartnerBack();
    }

    if (parts[2] == "HELLO")
    {
        if (n >= 4)
            RemoteName = CleanName(parts[3]);
        if (n >= 5)
            SetRemoteChar(parts[4]);
        if (n >= 6)
            PeerVoice = Clamp(int(parts[5]), -6, 6);
        PartnerBack();
        if (!bHelloDone)
        {
            bHelloDone = true;
            if (MayPeerSay())
            {
                LogMsg(RemoteName$" joined the game");
                ShowMsg(MsgConnected, RemoteName);
            }
        }
        SendStream("HELLO", "HELLOACK|"$PlayerName$"|"$MyChar()$"|"$Voice);
    }
    else if (parts[2] == "HELLOACK")
    {
        if (n >= 4)
            RemoteName = CleanName(parts[3]);
        if (n >= 5)
            SetRemoteChar(parts[4]);
        if (n >= 6)
            PeerVoice = Clamp(int(parts[5]), -6, 6);
        PartnerBack();
        if (!bHelloDone)
        {
            bHelloDone = true;
            if (MayPeerSay())
            {
                LogMsg("connected to "$RemoteName$"'s game");
                ShowMsg(MsgConnected, RemoteName);
            }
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
        if (GetExt() != None)
            Ext.PeerMoved();
        RVel.X = PeerFloat(parts[9], 1000000);
        RVel.Y = PeerFloat(parts[10], 1000000);
        RVel.Z = PeerFloat(parts[11], 1000000);
        RAnim = PeerAnim(parts[12]);
        RAnimRate = PeerFloat(parts[13], 10);
        k = int(parts[14]);
        // (a watched match plays its own hits, see CoopExtMatch)
        if (Puppet != None && k < RHealth && k >= 0 && RemoteMap == MapName() && (GetExt() == None || !GetExt().BlockSpells()))
            Puppet.Ouch();
        RHealth = k;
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
        ApplyRemoteSpell(int(parts[3]), sloc, srot, FClamp(PeerFloat(parts[9], 5), 0, 5), parts[10], soff);
    }
    else if (parts[2] == "PICK")
    {
        if (n < 9 || !InHostsWorld())
            return;
        sloc.X = PeerFloat(parts[5], 1000000);
        sloc.Y = PeerFloat(parts[6], 1000000);
        sloc.Z = PeerFloat(parts[7], 1000000);
        ApplyRemotePickup(parts[3], int(parts[4]), sloc, parts[8] == "1");
    }
    else if (parts[2] == "LTRIG")
    {
        if (n >= 4 && InHostsWorld())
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
    SendStream("HELLO", "HELLO|"$PlayerName$"|"$MyChar()$"|"$Voice);
    DebugLog("sent HELLO");
}

static function string CleanName(string s)
{
    local int i, c;
    local string o;

    for (i = 0; i < Len(s) && Len(o) < 20; i++)
    {
        c = Asc(Mid(s, i, 1));
        // 124 = '|', the protocol separator; from 8203 on: signs nobody sees
        // or that turn the writing around
        if (c >= 32 && (c < 127 || c > 159) && c != 124 && (c < 8203 || c > 8207) && (c < 8232 || c > 8238)
            && (c < 8294 || c > 8297) && c != 65279)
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

// One of the maps of our own game the launcher listed (no start or menu map).
function bool KnownMap(string map)
{
    return SafeMapName(map) && InStr(","$Caps(FollowMaps)$",", ","$Caps(map)$",") >= 0;
}

// Guest: to the host's map. The host never follows, a guest elsewhere is
// told again where the host is. bAsked: we asked for this map ourselves.
// bAnew: also if it is the one we are on (the host's started again).
function FollowPeerMap(string peerMap, optional bool bAsked, optional bool bAnew, optional int storyState)
{
    if (!SafeMapName(peerMap))
        return;
    if (Caps(peerMap) == MapName() && (bIsHost || !bAnew))
    {
        // (to start it again may be due already)
        if (!(PendingFollowMap ~= peerMap))
            PendingFollowMap = "";
        return;
    }
    if (bIsHost)
    {
        if (MayPeerSay())
            SendPeer("MAP|"$MapName());
        return;
    }
    if (!KnownMap(peerMap))
    {
        if (MayPeerSay())
            LogMsg("ignoring map "$peerMap$" from "$RemoteName$" (not one of ours)");
        return;
    }
    bFollowAsked = bAsked || (bFollowAsked && PendingFollowMap ~= peerMap);
    if (storyState > 0 || !(PendingFollowMap ~= peerMap))
        FollowState = storyState;
    PendingFollowMap = peerMap;
}

// The engine crashes when it frees destroyed actors (every save does) while
// the game is paused. Not at once after it either, to be safe.
function bool JustPaused()
{
    return Level.Pauser != "" || (PausedAt > 0 && Level.TimeSeconds >= PausedAt && Level.TimeSeconds - PausedAt < AFTER_PAUSE);
}

// After many map changes at most one per FOLLOW_GUARD: a partner cannot throw
// us from map to map. Not from the message itself: the game is in the middle of a frame.
function FollowTick()
{
    local string peerMap;
    local float guard;

    guard = FOLLOW_SOON;
    if (!bFollowAsked && Ext != None && Ext.FollowSlowly())
        guard = FOLLOW_GUARD;
    if (PendingFollowMap == "" || !bConnected || JustPaused() || Level.TimeSeconds - ReadyAt < guard)
        return;
    peerMap = PendingFollowMap;
    PendingFollowMap = "";
    if (!bFollowAsked && Ext != None && !Ext.MayFollow())
        return;
    LogMsg("following "$RemoteName$" to map "$peerMap);
    if (!bFollowAsked)
        ShowMsg(MsgFollowing, RemoteName, peerMap);
    if (Player != None)
    {
        // the map looks at the story when it starts
        if (FollowState > 0)
            Player.SetGameState("GState"$Right("00"$(FollowState - 1), 3));
        // (this map again: as it is at its start, not as it is now)
        if (Caps(peerMap) == MapName())
        {
            StartMapAnew(peerMap);
            return;
        }
        bReleased = true;
        Player.LoadLevel(peerMap$".unr");
        bReleased = false;
    }
}

// The host's map from its start (ours, if it names none we know). Not with LoadLevel: that first writes down the
// companions as they are now (SavePActors), who then stand there again
// instead of those of the map's start - and it crashed right after a load.
function StartMapAnew(string map)
{
    if (!KnownMap(map))
        map = MapName();
    PendingFollowMap = "";
    Player.StopAllMusic(1.0);
    HPConsole(Player.Player.Console).ChangeLevel(map$".unr", true);
}

function bool JustReady()
{
    return Level.TimeSeconds - ReadyAt < JUST_READY;
}

// What our own game wants to do (CoopHarry). True: not now, the extension
// asks the host for it. bReleased: the host's go, done here at once.
function bool CatchCommand(string Command)
{
    if (bReleased || !(Left(Command, 8) ~= "LOADGAME") || GetExt() == None)
        return false;
    return Ext.CatchLoad();
}

function bool CatchTravel(string map)
{
    if (bReleased || GetExt() == None)
        return false;
    if (Right(map, 4) ~= ".unr")
        map = Left(map, Len(map) - 4);
    return Ext.CatchTravel(map);
}

function bool QuickKey(bool bLoad)
{
    return GetExt() != None && Ext.QuickKey(bLoad);
}

function bool CatchSave()
{
    return !bSaveFromPeer && GetExt() != None && Ext.CatchSave();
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
    local int k;
    local float charge;

    if (Link == None || !Link.bRemoteKnown)
        return;
    for (k = 0; PlayerSpell(k) != s.Class; k++)
        if (PlayerSpell(k) == None)
            return;
    tname = "";
    if (s.TargetActor != None)
    {
        if (GetExt() != None)
            tname = Ext.FoeName(s.TargetActor);
        if (tname == "")
            tname = string(s.TargetActor.Name);
    }
    // the sword's own charge: it makes the size and the damage of its fire
    charge = s.SpellCharge;
    if (spellSwordFire(s) != None && baseWand(Player.Weapon) != None)
        charge = baseWand(Player.Weapon).fSwordFXTime / baseWand(Player.Weapon).fSwordFXTimeSpan;
    SendPeer("SP|"$k
        $"|"$s.Location.X$"|"$s.Location.Y$"|"$s.Location.Z
        $"|"$s.Rotation.Pitch$"|"$s.Rotation.Yaw
        $"|"$charge
        $"|"$tname
        $"|"$s.TargetOffset.X$"|"$s.TargetOffset.Y$"|"$s.TargetOffset.Z);
    SentCount++;
}

// The spells a player can cast, by number. Never a name from the partner: the
// monsters' spells (fire, webs, acid) would hurt us.
static function class<baseSpell> PlayerSpell(int k)
{
    switch (k)
    {
        case 0: return class'spellFlipendo';
        case 1: return class'spellLumos';
        case 2: return class'spellAlohomora';
        case 3: return class'spellSkurge';
        case 4: return class'spellRictusempra';
        case 5: return class'spellDiffindo';
        case 6: return class'spellSpongify';
        case 7: return class'spellDuelRictusempra';
        case 8: return class'spellDuelMimblewimble';
        case 9: return class'spellDuelExpelliarmus';
        case 10: return class'spellSwordFire';
    }
    return None;
}

function ApplyRemoteSpell(int k, vector loc, rotator rrot, float charge, string targetName, vector off)
{
    local class<baseSpell> c;
    local baseSpell s;
    local Actor t;
    local Actor own;

    c = PlayerSpell(k);
    if (Player == None || c == None || RemoteMap != MapName())
        return;
    // not while we play a duel alone (the partner only watches)
    if (GetExt() != None && !GetExt().AllowPeerSpell())
        return;
    // the spells of a duel only in the one we watch (they need its wand)
    if (k >= 7 && k <= 9 && (GetExt() == None || GetExt().RemoteSpellWand() == None))
        return;
    // the sword's fire only while we have the sword too (both get it at once)
    if (k == 10 && (baseWand(Player.Weapon) == None || !baseWand(Player.Weapon).bUsingSword))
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
    if (GetExt() != None)
        t = Ext.FoeNamed(targetName);
    if (t == None)
        t = FindActorByName(targetName);
    if (t == Player)   // never aimed at our own figure
        t = None;
    own = Player;
    if (Puppet != None && !Puppet.bHidden)
        own = Puppet;
    if (k == 0)
        c = class'CoopFlipendo';
    bApplyingRemote = true;
    s = Spawn(c, own, , loc, rrot);
    if (s != None)
    {
        s.Instigator = Pawn(own);
        if (GetExt() != None)
            s.InitSpell(own, t, off, charge, GetExt().RemoteSpellWand());
        else
            s.InitSpell(own, t, off, charge);
        if (spellSwordFire(s) != None)
            spellSwordFire(s).DamagePercent(FClamp(charge, 0, 1));
        if (own == Puppet && Puppet != None)
            Puppet.CastSounds(s.SpellType);
    }
    bApplyingRemote = false;
}

function BroadcastPickup(HProp p)
{
    local int k;
    local string body;

    if (Link == None)
        return;
    // HP2 Coop Launcher: a thrown-out item is sent by the extension
    if (GetExt() != None && Ext.OwnPickup(p))
        return;
    k = -1;
    if (GetExt() != None)
        k = Ext.PickKind(p);
    body = "PICK|"$string(p.Name)$"|"$k
        $"|"$p.Location.X$"|"$p.Location.Y$"|"$p.Location.Z
        $"|"$int(GetExt() != None && Ext.LevelsOwn(p));
    if (GetExt() != None && Ext.LevelsOwn(p) && !bIsHost)   // (the guest asks for the host's)
        Ext.TookItem(body);
    SendPeer(body);
}

// Guest: the host is on the map we are on. It may have gone on already, and
// the next map has things with the same names.
function bool InHostsWorld()
{
    return bIsHost || (RemoteMap == MapName() && (GetExt() == None || !Ext.OldWorld()));
}

// (a bean is a bean, whatever its colour)
function bool SameKind(int a, int b)
{
    return a == b || (a >= 0 && a <= 5 && b >= 0 && b <= 5);
}

// bOwn: the level's own, which has the same name in both games. What came
// up during play may have the name of another one here: it is found by its
// place and kind.
function ApplyRemotePickup(string aname, int k, vector loc, bool bOwn)
{
    local HProp p;
    local HProp best;
    local float d;
    local float bestd;

    if (Player == None)
        return;
    if (bOwn || k < 0)
    {
        p = HProp(FindActorByName(aname));
        if (p == None)
            return;
        // (one thrown out later may have got the name of one long gone)
        if (GetExt() != None && Level.Group == 'CoopOwn' && bOwn != Ext.LevelsOwn(p))
            return;
        // nothing one picks up, already collected here (own pickup or an
        // earlier sync), or not the kind they say
        if (!p.bPickupOnTouch || (GetExt() != None && !SameKind(Ext.PickKind(p), k)) || p.IsInState('PickupProp') || p.bHidden)
            return;
    }
    else
    {
        if (GetExt() == None)
            return;
        best = None;
        bestd = 300.0;
        foreach RadiusActors(class'HProp', p, 300.0, loc)
        {
            if (!p.bPickupOnTouch || p.IsInState('PickupProp') || p.bHidden)
                continue;
            // HP2 Coop Launcher: a thrown-out item has its own sync
            if (Ext.SharedPickup(p) || Ext.LevelsOwn(p))
                continue;
            if (!SameKind(Ext.PickKind(p), k))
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
        {
            Ext.PeerTookSaved(k, loc);
            return;
        }
    }
    // HP2 Coop Launcher: the guest is not even near it (one of these ends a
    // challenge, others are part of the story), or their place does not count yet
    if (bIsHost && VSize(p.Location - RLoc) > PICKUP_REACH && GetExt() != None && Ext.LateFind(p))
    {
        TakeForPeer(p);
        return;
    }
    if (bIsHost && (VSize(p.Location - RLoc) > PICKUP_REACH || !PickCounts(p, k < 0)))
    {
        HoldPick(string(p.Name), k < 0, VSize(p.Location - RLoc) > PICKUP_REACH);
        return;
    }
    TakeForPeer(p);
}

// Host: a bean, an ingredient, a card or a star may go at once; what is part
// of the story only once the guest's place counts.
function bool PickCounts(HProp p, bool bStory)
{
    return !bStory || WizardCardIcon(p) != None || p.IsA('ChallengeStar') || GetExt() == None || Ext.PeerSettled();
}

// Host: the guest was elsewhere a moment ago. The pickup waits until their
// place counts, and is forgotten if they jump elsewhere before. (Far away:
// the news of the jump that brought them there may still be on its way.)
function HoldPick(string aname, bool bStory, bool bFar)
{
    local int i, free;

    free = -1;
    for (i = 0; i < ArrayCount(HeldPicks); i++)
    {
        if (HeldPicks[i] == aname)
            return;
        if (HeldPicks[i] == "")
            free = i;
    }
    if (free < 0)
        return;
    HeldPicks[free] = aname;
    HeldStory[free] = byte(bStory);
    HeldFar[free] = byte(bFar);
    HeldAt[free] = Level.TimeSeconds;
    HeldJumps[free] = 0;
    if (GetExt() != None)
        HeldJumps[free] = Ext.PeerJumps();
}

// (one at a time: each looks through all actors)
function HeldPickTick()
{
    local int i, k;
    local HProp p;

    if (Level.TimeSeconds < HeldTickAt && HeldTickAt - Level.TimeSeconds < 1)
        return;
    for (k = 1; k <= ArrayCount(HeldPicks); k++)
    {
        i = (HeldLast + k) % ArrayCount(HeldPicks);
        if (HeldPicks[i] == "")
            continue;
        HeldLast = i;
        HeldTickAt = Level.TimeSeconds + 0.05;
        p = HProp(FindActorByName(HeldPicks[i]));
        if (p == None || p.IsInState('PickupProp') || p.bHidden || GetExt() == None
            || Level.TimeSeconds - HeldAt[i] > HELD_PICK_MAX || Ext.PeerJumps() > HeldJumps[i] + HeldFar[i])
        {
            if (p != None && MayPeerSay())
                DebugLog("remote pickup refused: "$p.Name);
            HeldPicks[i] = "";
        }
        else if (VSize(p.Location - RLoc) <= PICKUP_REACH && PickCounts(p, HeldStory[i] != 0))
        {
            HeldPicks[i] = "";
            TakeForPeer(p);
        }
        return;
    }
}

function TakeForPeer(HProp p)
{
    DebugLog("remote pickup: "$p.Name);
    bApplyingRemote = true;
    p.DoPickupProp();
    bApplyingRemote = false;
    if (GetExt() != None)
        Ext.PeerTook(p);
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
    // (a late word is made good by OB)
    if (bIsHost && (VSize(t.Location - RLoc) > t.fDistanceCheck + PICKUP_REACH || (GetExt() != None && !Ext.PeerSettled())))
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
    // (each time makes new sparks)
    if (Level.Pauser == "" && Level.TimeSeconds >= WandFXAt)
    {
        WandFXAt = Level.TimeSeconds + 0.25;
        // (a watched duel shows the glow of the chosen spell instead)
        Puppet.SetWandFX(bRemoteWandFX && (GetExt() == None || !GetExt().BlockSpells()));
    }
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

function OnDowned(bool bByDoor)
{
    bDowned = true;
    bCrushed = bByDoor;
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
      case "BM":
        return 1;
      case "EN":
      case "CN":
      case "CG":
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
      case "OB":
      case "CT":
      case "TM":
      case "TS":
      case "SW":
      case "OA":
      case "OR":
      case "EO":
      case "ED":
      case "EB":
      case "ES":
      case "EQ":
      case "EL":
      case "ET":
      case "ER":
      case "EP":
      case "EC":
      case "EH":
      case "PD":
      case "VN":
      case "SG":
      case "CB":
      case "GC":
      case "GA":
      case "GB":
      case "GP":
      case "GI":
      case "GN":
      case "GL":
      case "GF":
      case "GX":
      case "GS":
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
    if (GetExt() != None && Ext.KeepBack(kind))
        return;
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

function OnSaveBookTaken(SavePoint b)
{
    if (GetExt() != None && b != None)
        Ext.OnSaveBookTaken(b);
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
    // we let go of the partner for another level, and it never came (the
    // engine drops a change asked for while it still loads)
    if (LeftAt != 0 && Link == None && bSessionActive && WallPassed(LeftAt, LEAVE_WAIT))
    {
        LeftAt = 0;
        LogMsg("the level stayed: back to the partner");
        if (GetExt() != None)
            Ext.LevelStayed();
        if (bWasHost)
            Host(LastPort);
        else
            ConnectTo(LastHost, LastPort);
    }
    // paused: we tick only so the extension sees the partner come back
    if (Level.Pauser != "")
    {
        PausedAt = Level.TimeSeconds;
        if (GetExt() != None)
            Ext.PausedTick(dt);
        return;
    }
    WandSizeTick();
    // a trigger may dress our figure as Harry at any time
    if (Ext != None && Player != None && !Player.bIsGoyle && !Player.IsA('FlyingCarHarry') && Ext.BareLook(Player))
        LogMsg("look: Harry's skins taken off "$MyChar());
    // (a new model costs an actor: not while paused, not again at once)
    if (Puppet != None && Puppet.CharId != RemoteChar && Level.TimeSeconds >= CharAt)
    {
        CharAt = Level.TimeSeconds + 2;
        ApplyRemoteCharacter();
    }
    HeldPickTick();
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
            bReleased = true;   // the start of our own game, not a load for both
            Player.ConsoleCommand("LoadGame 0");
            bReleased = false;
            return;
        }
        if (GetExt() != None)
            Ext.ChapterStart();
        StartMapAnew("");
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
    if (bConnected && LastAnnouncedMap != MapName())
    {
        LastAnnouncedMap = MapName();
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
    LeftAt = Max(1, WallSeconds());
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
