//================================================================================
// CoopExtRejoin - when the partner drops out of a running game.
//
// The launchers rebuild a broken connection by themselves, and a joiner whose
// game was gone can come back ("Rejoin" in the launcher). Meanwhile:
//  - the host sees that they wait for the partner, and can choose "Play on
//    alone" in the ESC menu (then nobody can rejoin; the launcher hears it);
//  - the joiner sees that the connection is being rebuilt;
//  - a joiner whose game was started again (from the last shared save, on
//    the host's map) is placed beside the host once both are on that map.
// While waiting, the whole game is paused (enemies, boss fights, timers,
// spells), until the partner is back or "Play on alone" is chosen. It pauses
// at the first sign: our launcher says the partner's game or the link is
// gone (L|AWAY), or no data came for FREEZE_AFTER seconds. Silence is
// counted in real time: the game clock stands still while paused. The
// co-op link keeps ticking while paused (CoopLink, CoopManager), but the
// manager's sending runs on the game clock: a paused game (ours or the ESC
// menu) sends a sign of life (RJALIVE) instead, and any data from the
// partner ends our pause - so two paused games never wait for each other.
// A partner back from a drop-out first watches their cutscenes (alone, they
// may skip them) and is placed beside the host; the host stays paused until
// then (RJOK), so neither plays on without the other. The joiner's game is
// paused too between their cutscenes and the placing: both go on together.
// The same when both start from the last shared save (launcher start point
// "save"): the host waits paused until the joiner stands beside them.
// "L|..." are messages between this game and its own launcher.
//================================================================================

class CoopExtRejoin extends Object
  config(HP2Coop);

const HINT_AFTER = 12.0;   // seconds without the partner (a level change takes a few)
const FREEZE_AFTER = 1.5;  // seconds of silence from a partner who was here on this level
const ALIVE_EVERY = 0.5;   // sign of life while our game is paused
const HERE_REPEATS = 180;  // about 3 minutes (the joiner may watch cutscenes first)
const BACK_WAIT_MAX = 180.0; // host: stays paused at most this long for the joiner's placing
const FIRST_WAIT_MAX = 180.0; // a new co-op game waits at most this long for the partner's first join
const HELLO_EVERY = 0.5;

var CoopManager Mgr;

// Across levels: class defaults live as long as the game runs.
// Kept in HP2Coop.ini: our package is loaded again after each level
// change (its defaults would start over); the launcher writes the file
// fresh at every game start, so they start empty with a new game.
var config bool bWasConnected;   // the partner was connected in this game
var config bool bLeft;           // the partner is gone for good
var config bool bAlone;          // host: plays on alone
var config string LastName;      // the partner's name
var config string RejoinId;      // joiner: this start from the shared save (the host loads it once)
var config string LastReloadId;  // host: the joiner's start we loaded the shared save for
var config int LastReloadAt;     // host: wall clock of that load
const RELOAD_EVERY = 120;        // a partner cannot make us load again and again

var float Away;           // seconds without data from the partner (real time)
var int LastRecv;         // the manager's receive counter when we last looked
var bool bSeenHere;       // data came from the partner on this level
var bool bLauncherAway;   // our launcher: the partner's game or link is gone
var bool bWasLost;        // we waited for them (they come back from a drop-out)
var float AliveIn;
var bool bRejoinPending;  // host: the partner is back after a wait; tell them where we are
var int HereSent;
var float HereIn;         // real time to the next RJHERE
var bool bAwaitPlaced;    // host: the partner is back, paused until they stand beside us
var float BackFor;
var float PlaceWait;      // joiner: paused waiting to be placed (real time)
var bool bPausedByUs;
var CoopExtMatch Match;   // also holds the game: choosing who plays, watching
var string SavedPausedMessage;
const PAUSER = "HP2Coop";

var config string StartPartner; // from the launcher: shown before the partner has joined
var float FirstWait;       // real time waited for the partner's first join
var float HelloIn;
var string FirstJoinText;
var bool bReloadAcked;     // joiner: the host is at the shared save too
var bool bPlacingFromSave; // host: at the shared save, waiting to place the joiner
var float SavedIn;
var string MsgReload;
var string WaitHostText, WaitGuestText, WaitShortText, WaitBackText, AloneButtonText, AloneTipText, MsgAlone;

function Init(CoopManager m)
{
    Mgr = m;
    WaitHostText = Mgr.Text("RejoinWaitText");
    WaitGuestText = Mgr.Text("RejoinReconnectText");
    WaitShortText = Mgr.Text("MsgWaiting");
    WaitBackText = Mgr.Text("RejoinBackText");
    FirstJoinText = Mgr.Text("FirstJoinText");
    AloneButtonText = Mgr.Text("AloneButtonText");
    AloneTipText = Mgr.Text("AloneTipText");
    MsgAlone = Mgr.Text("MsgPlayingAlone");
    MsgReload = Mgr.Text("MsgRejoinReload");
    // until the partner's greeting is here
    if (Mgr.RemoteName == "")
        Mgr.RemoteName = PartnerName();
}

function LevelReset()
{
    Away = 0;
    HereSent = 0;
    LastRecv = 0;
    bSeenHere = false;
}

function Tick(float dt)
{
    if (Mgr.bConnected && Mgr.bHelloDone && Mgr.RemoteName != "")
    {
        if (default.LastName != Mgr.RemoteName)
        {
            default.LastName = Mgr.RemoteName;
            Keep();
        }
    }
    // waiting for the partner's first join: keep knocking (our game is
    // paused, so the manager's own handshake stands still)
    if (AwaitingFirstJoin())
    {
        FirstWait += dt;
        if (FirstWait >= FIRST_WAIT_MAX)
            Mgr.LogMsg("rejoin: the partner did not join in time, going on");
    }
    // the joiner's greeting (SendHello does nothing once it is answered)
    if (AwaitingFirstJoin() || (!Mgr.bIsHost && Mgr.Level.Pauser != ""))
    {
        HelloIn -= dt;
        if (HelloIn <= 0)
        {
            HelloIn = HELLO_EVERY;
            Mgr.SendHello();
        }
    }
    // our game is paused: its normal sending stands still
    if (Mgr.Level.Pauser != "" && default.bWasConnected)
    {
        AliveIn -= dt;
        if (AliveIn <= 0)
        {
            AliveIn = ALIVE_EVERY;
            Mgr.SendPeer("RJALIVE");
        }
    }
    if (Mgr.HeardCount != LastRecv)
    {
        // data from the partner
        LastRecv = Mgr.HeardCount;
        // the first contact since our game started (new game or rejoin),
        // or back after a drop-out: "connected with ..." once, on both sides
        if ((bWasLost || (!default.bWasConnected && Mgr.bSessionActive))
            && CoopExtMain(Mgr.Ext) != None)
            CoopExtMain(Mgr.Ext).ShowAlways(Mgr.StrReplace(Mgr.MsgConnected, "{name}", PartnerName()));
        // back after a wait: tell them where we are (host)
        if (bWasLost && Mgr.bIsHost)
        {
            Mgr.LogMsg("rejoin: "$Mgr.RemoteName$" is back, paused until they stand beside us");
            bRejoinPending = true;
            bAwaitPlaced = true;
            BackFor = 0;
            HereSent = 0;
            HereIn = 0;
        }
        bWasLost = false;
        bLauncherAway = false;
        bSeenHere = true;
        if (!default.bWasConnected || default.bLeft)
        {
            default.bWasConnected = true;
            default.bLeft = false;
            Keep();
        }
        Away = 0;
    }
    else if (default.bWasConnected)
    {
        Away += dt;
        if (bLauncherAway || Away >= HINT_AFTER)
        {
            // gone (again)
            bWasLost = true;
            bAwaitPlaced = false;
            bRejoinPending = false;
        }
    }
    // host, started from the last shared save: once the joiner is here,
    // tell them where we are and wait for them (as after a drop-out)
    if (Mgr.bIsHost && Mgr.bRejoinPlace && Mgr.bConnected && AwaitingPlace())
    {
        Mgr.LogMsg("rejoin: started from the shared save, waiting for "$Mgr.RemoteName$" to stand beside us");
        Mgr.bRejoinPlace = false;
        Mgr.SaveConfig();
        bPlacingFromSave = true;
        bRejoinPending = true;
        bAwaitPlaced = true;
        BackFor = 0;
        HereSent = 0;
        HereIn = 0;
    }
    if (AwaitingPlace())
    {
        PlaceWait += dt;
        if (PlaceWait > BACK_WAIT_MAX)
        {
            Mgr.LogMsg("rejoin: the partner did not come in time, going on");
            Mgr.bRejoinPlace = false;
            Mgr.SaveConfig();
        }
    }
    if (bAwaitPlaced)
    {
        BackFor += dt;
        if (BackFor > BACK_WAIT_MAX)
        {
            Mgr.LogMsg("rejoin: "$Mgr.RemoteName$" was not placed in time, going on");
            bAwaitPlaced = false;
        }
    }

    // joiner, back from the shared save: the host loads it too, so both
    // worlds are the same (doors, switches, enemies, pickups)
    if (!Mgr.bIsHost && Mgr.bRejoinPlace && Mgr.bConnected && !bReloadAcked && !Mgr.bRejoinLoad && !Mgr.bChapterReload)
    {
        if (default.RejoinId == "")
        {
            default.RejoinId = string(Rand(1000000000))$"x"$string(Rand(1000000000));
            Keep();
        }
        SavedIn -= dt;
        if (SavedIn <= 0)
        {
            SavedIn = 1.0;
            Mgr.SendPeer("RJSAVED|"$default.RejoinId);
        }
    }

    PauseTick();

    // real time: our game is paused meanwhile
    HereIn -= dt;
    // (the joiner checks the map: their paused game sends no state to compare)
    if (bRejoinPending && Mgr.bConnected && Mgr.Player != None && HereIn <= 0)
    {
        HereIn = 1.0;
        Mgr.SendPeer("RJHERE|"$Mgr.MapName()$"|"$int(Mgr.Player.Location.X)$"|"$int(Mgr.Player.Location.Y)$"|"$int(Mgr.Player.Location.Z)$"|"$(Mgr.Player.Rotation.Yaw & 65535));
        if (++HereSent >= HERE_REPEATS)
        {
            bRejoinPending = false;
            bAwaitPlaced = false;
        }
    }
}

function bool PeerMessage(out string parts[24], int n)
{
    if (parts[2] == "L")
    {
        // from our own launcher: the partner is gone for good
        if (n >= 4 && parts[3] == "GONE")
        {
            if (default.bLeft)
                return true;   // the launcher repeats it
            default.bLeft = true;
            Keep();
            bRejoinPending = false;
        }
        else if (n >= 4 && parts[3] == "AWAY" && default.bWasConnected)
        {
            bLauncherAway = true;
            Mgr.LogMsg("rejoin: our launcher says the partner is gone");
        }
        return true;
    }
    if (parts[2] == "BYE")
    {
        if (!default.bLeft)
        {
            default.bLeft = true;
            Keep();
        }
        bRejoinPending = false;
        return true;
    }
    if (parts[2] == "RJHERE")
    {
        if (n >= 8 && parts[3] == Mgr.MapName())
            PlaceBesidePartner(parts[4], parts[5], parts[6], parts[7]);
        return true;
    }
    if (parts[2] == "RJALIVE")   // counted as data by the manager
        return true;
    if (parts[2] == "RJSAVED")
    {
        if (n >= 4 && Mgr.bIsHost)
            ReloadForJoiner(parts[3]);
        return true;
    }
    if (parts[2] == "RJRELOADED")
    {
        if (!Mgr.bIsHost && Mgr.bRejoinPlace && !bReloadAcked)
        {
            bReloadAcked = true;
            Mgr.LogMsg("rejoin: "$Mgr.RemoteName$" is at the shared save too");
            // their game starts anew: greet it again (see Tick)
            if (n >= 4 && parts[3] == "load")
                Mgr.bHelloDone = false;
            // the host loaded it for us (not: both started from it)
            if (n >= 4 && parts[3] == "load" && CoopExtMain(Mgr.Ext) != None)
                CoopExtMain(Mgr.Ext).ShowAlways(MsgReload);
        }
        return true;
    }
    if (parts[2] == "RJOK")
    {
        if (bAwaitPlaced)
            Mgr.LogMsg("rejoin: "$Mgr.RemoteName$" is ready, going on");
        bPlacingFromSave = false;   // a later return of theirs needs a load again
        bRejoinPending = false;
        bAwaitPlaced = false;
        return true;
    }
    return false;
}

// Host: the joiner came back from the last shared save. Our world went on
// since (doors opened, enemies beaten), theirs is the save's: load it here
// too. Once per start of theirs, and only while we wait for them after a
// drop-out (a partner cannot make us load at any other time).
function ReloadForJoiner(string id)
{
    if (Len(id) > 24 || Mgr.Player == None)
        return;
    // loaded it for them already
    if (id == default.LastReloadId)
    {
        Mgr.SendPeer("RJRELOADED|load");
        return;
    }
    // started from it ourselves (start point "last shared save")
    if (Mgr.bRejoinPlace || bPlacingFromSave)
    {
        Mgr.SendPeer("RJRELOADED");
        return;
    }
    if (!bAwaitPlaced)
        return;
    // the last one was a moment ago: no load, they stand beside us as we are
    if (default.LastReloadAt != 0 && !Mgr.WallPassed(default.LastReloadAt, RELOAD_EVERY))
    {
        Mgr.LogMsg("rejoin: "$Mgr.RemoteName$" came back again too soon: no load this time");
        Mgr.SendPeer("RJRELOADED");
        return;
    }
    default.LastReloadAt = Mgr.WallSeconds();
    default.LastReloadId = id;
    Keep();
    Mgr.LogMsg("rejoin: "$Mgr.RemoteName$" came back from the shared save: loading it here too");
    bRejoinPending = false;
    bAwaitPlaced = false;
    Mgr.bRejoinPlace = true;
    Mgr.SaveConfig();
    Mgr.SendPeer("RJRELOADED|load");
    if (Mgr.Level.Pauser == PAUSER)
        Mgr.Level.Pauser = "";
    bPausedByUs = false;
    Mgr.Player.ConsoleCommand("LoadGame 0");
}

// Our game was started again (from the last shared save): stand beside
// the host, where they play on. Only after such a load (a running game is
// never moved), once; the host asks until we answer.
// The host's place comes with the message (their game is paused: no
// position updates meanwhile).
function PlaceBesidePartner(string sx, string sy, string sz, string syaw)
{
    local vector L;
    local rotator R;

    if (Mgr.bIsHost)
        return;
    // not before our save is loaded (it sets our place), nor in a cutscene:
    // the host asks again
    if (Mgr.Player == None || Mgr.bDowned || Mgr.InCutscene() || Mgr.bChapterReload || Mgr.bRejoinLoad || !Mgr.bConnected)
        return;
    if (!Mgr.bRejoinPlace)
    {
        Mgr.SendPeer("RJOK");
        return;
    }
    // not before the host is at the shared save too (their place before
    // that is in another world)
    if (!bReloadAcked)
        return;
    L.X = class'CoopManager'.static.PeerFloat(sx, 1000000);
    L.Y = class'CoopManager'.static.PeerFloat(sy, 1000000);
    L.Z = class'CoopManager'.static.PeerFloat(sz, 1000000);
    R.Yaw = int(syaw) & 65535;
    Mgr.bRejoinPlace = false;
    Mgr.SaveConfig();
    Mgr.SendPeer("RJOK");
    if (!Mgr.Player.SetLocation(Mgr.SpotBeside(L, R)))
        Mgr.Player.SetLocation(L);
    Mgr.Player.Velocity = vect(0,0,0);
    Mgr.LogMsg("rejoin: placed beside "$Mgr.RemoteName);
}

// Paused while waiting. The ESC menu pauses and unpauses on its own; we
// pause again after it, and only take back our own pause.
function PauseTick()
{
    if (Waiting() || (Match != None && Match.Pauses()))
    {
        if (Mgr.Level.Pauser == "")
        {
            Mgr.Level.Pauser = PAUSER;
            if (!bPausedByUs)
                Mgr.LogMsg("game paused (partner away, or a duel / Quidditch)");
            bPausedByUs = true;
        }
        // our hint replaces the engine's "PRESS ESC TO EXIT"
        if (Console() != None && Console().PausedMessage != "")
        {
            SavedPausedMessage = Console().PausedMessage;
            Console().PausedMessage = "";
        }
    }
    // ours, also one a loaded save brought along (saved while we waited)
    else if (bPausedByUs || Mgr.Level.Pauser == PAUSER)
    {
        bPausedByUs = false;
        if (Mgr.Level.Pauser == PAUSER)
            Mgr.Level.Pauser = "";
        if (Console() != None && SavedPausedMessage != "")
            Console().PausedMessage = SavedPausedMessage;
        Mgr.LogMsg("game goes on");
    }
}

// We paused the game (CoopHarry ignores spells meanwhile).
function bool PausedByUs()
{
    return bPausedByUs;
}

function HPConsole Console()
{
    if (Mgr.Player == None || Mgr.Player.Player == None)
        return None;
    return HPConsole(Mgr.Player.Player.Console);
}

// The partner dropped out and may come back.
// The partner is away, or back but not yet beside us (the game is paused).
function bool Waiting()
{
    if (default.bLeft || default.bAlone)
        return false;
    if (AwaitingFirstJoin())
        return true;
    if (AwaitingPlace())
        return true;
    if (!default.bWasConnected)
        return false;
    if (bAwaitPlaced)
        return true;
    if (bLauncherAway || Away >= HINT_AFTER)
        return true;
    // a partner who was here on this level: the first silence
    return bSeenHere && Away >= FREEZE_AFTER;
}

// Our game was started from a save to continue with the partner (joiner:
// back from a drop-out, or both: start point "last shared save"). After
// our cutscenes we wait (paused): the joiner until the host tells them
// their place, the host until the joiner is here.
function bool AwaitingPlace()
{
    if (!Mgr.bRejoinPlace || Mgr.bChapterReload || Mgr.bRejoinLoad || Mgr.Player == None || Mgr.InCutscene())
        return false;
    return Mgr.bIsHost || Mgr.bConnected;
}

// A new co-op game: nothing happens until the partner has joined for the
// first time (no cutscene, no enemy), so both start together. Their
// handshake arrives while we are paused (CoopLink ticks on).
function bool AwaitingFirstJoin()
{
    return Mgr.bSessionActive && !default.bWasConnected && !default.bLeft && !default.bAlone
        && FirstWait < FIRST_WAIT_MAX;
}

// Long enough to be a drop-out (not a level change or a short gap).
function bool Lost()
{
    return Waiting() && !bAwaitPlaced && !AwaitingPlace() && (bLauncherAway || Away >= HINT_AFTER);
}

function string HintText()
{
    if (!Waiting())
        return "";
    if (AwaitingFirstJoin())
        return FirstJoinText;
    if (bAwaitPlaced)
        return WaitBackText;
    if (!Lost())
        return WaitShortText;
    if (Mgr.bIsHost)
        return WaitHostText;
    return WaitGuestText;
}

function string PartnerName()
{
    if (StartPartner != "")
        return class'CoopManager'.static.CleanName(StartPartner);
    return default.LastName;
}

// ESC menu button (host only, while waiting).
function bool MenuShowAlone()
{
    return Mgr.bIsHost && (Lost() || AwaitingPlace() || AwaitingFirstJoin());
}

function string AloneTip()
{
    return class'CoopManager'.static.StrReplace(AloneTipText, "{name}", default.LastName);
}

// Write the session state to HP2Coop.ini (see the config vars).
function Keep()
{
    bWasConnected = default.bWasConnected;
    bLeft = default.bLeft;
    bAlone = default.bAlone;
    LastName = default.LastName;
    RejoinId = default.RejoinId;
    LastReloadId = default.LastReloadId;
    LastReloadAt = default.LastReloadAt;
    SaveConfig();
}

function PlayAlone()
{
    default.bAlone = true;
    Keep();
    bRejoinPending = false;
    Mgr.SendLauncher("SOLO");
    Mgr.ShowMsg(MsgAlone);
    Mgr.LogMsg("rejoin: playing on alone");
}
