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

const RETURNS_MAX = 3;         // guest: the host comes back into our game at most so often after "Play on alone"
const HINT_AFTER = 12.0;   // seconds without the partner (a level change takes a few)
const FREEZE_AFTER = 1.5;  // seconds of silence from a partner who was here on this level
const ALIVE_EVERY = 0.5;   // sign of life while our game is paused
const HERE_REPEATS = 180;  // about 3 minutes (the joiner may watch cutscenes first)
const BACK_WAIT_MAX = 180.0; // host: stays paused at most this long for the joiner's placing
const ANEW_WAIT_MAX = 20.0;   // joiner: ... when our map only started anew (the host does not wait)
const FIRST_WAIT_MAX = 180.0; // a new co-op game waits at most this long for the partner's first join
const HELLO_EVERY = 0.5;
const PAUSE_POOL = 180.0;  // short silences and returns pause us this long in all ...
const PAUSE_BACK = 0.2;    // ... and so much of it comes back each second we play
const PAUSE_KEEP = 10.0;
const AWAY_COST = 5.0;     // a short drop-out our launcher told us of counts this much at least
const PLACE_TRIES = 5;
const OPENING_LATE = 5.0;  // ... looked at first only this long after its start
const OPENING_AFTER = 1.0; // a map begun anew: so long after its opening cutscenes we go beside the host
const PLACE_BUTTON = 30.0; // joiner: so long waiting for our place, then the button is there

var CoopManager Mgr;

// Across levels: class defaults live as long as the game runs.
// Kept in HP2Coop.ini: our package is loaded again after each level
// change (its defaults would start over); the launcher writes the file
// fresh at every game start, so they start empty with a new game.
var config bool bWasConnected;   // the partner was connected in this game
var config bool bLeft;           // the partner is gone for good
var config bool bAlone;          // plays on alone (guest: until the host is heard again)
var float OpeningAt;             // game time an opening cutscene of this map was last seen
var config bool bWentOn;         // guest: our world went on while the host was away
var config string LastName;      // the partner's name
var config string RejoinId;      // joiner: this start from the shared save (the host loads it once)
var config string LastReloadId;  // host: the joiner's start we loaded the shared save for
var config bool bNoSave;         // joiner: started without a shared save (launcher), not placed yet
var config bool bShortWait;      // joiner: only our map started anew (FetchAll)
var int ReloadAskAt;             // host: they asked for it last
var config int Reloads;          // host: how often already: each time it takes twice as long until the next
var config int LastReloadAt;     // host: wall clock of that load
var config float PauseUsed;      // of PAUSE_POOL
var config bool bPauseSpent;     // all of it: only a real drop-out pauses now (it has a button)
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
var int SaveSince;        // a save has been waiting to be written since
var bool bAwaitPlaced;    // host: the partner is back, paused until they stand beside us
var float BackFor;
var float PlaceWait;      // joiner: paused waiting to be placed (real time)
var int PlaceTries;       // joiner: no room beside the host yet
var config int Returns;       // guest: how often the host came back after we had played on alone
var float PauseKept;      // PauseUsed on the disk
var int LeftAt;           // wall clock: their last good-bye
var bool bPausedByUs;
var CoopExtSession Session; // a common pause
var CoopExtProgress Progress;
var CoopExtMatch Match;   // also holds the game: choosing who plays, watching
var string SavedPausedMessage;
const PAUSER = "HP2Coop";
const SAVE_TIME = 2;             // a save is written within this time, or not at all

var config string StartPartner; // from the launcher: shown before the partner has joined
var float FirstWait;       // real time waited for the partner's first join
var float HelloIn;
var string FirstJoinText, AloneWatchTipText, AloneLoadTipText;
var string AloneHintText;    // where the button for it is
var bool bCameAnew;        // guest: this map began anew, and no common save was made since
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
    AloneWatchTipText = Mgr.Text("AloneWatchTipText");
    AloneLoadTipText = Mgr.Text("AloneLoadTipText");
    AloneHintText = Mgr.Text("AloneHintText");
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
    OpeningAt = 0;
    bCameAnew = !Mgr.bIsHost && default.bNoSave;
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
    // (what came just before we ended co-op is no sign that they are back)
    if (Mgr.HeardCount != LastRecv && Mgr.bSessionActive)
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
            bAwaitPlaced = !default.bPauseSpent;
            BackFor = 0;
            HereSent = 0;
            HereIn = 0;
        }
        if (!Mgr.bIsHost && default.bAlone && default.bWentOn && default.Returns >= RETURNS_MAX)
        {
            EndCoop();
            return;
        }
        if (!Mgr.bIsHost && default.bAlone)
        {
            default.bAlone = false;
            Keep();
        }
        bWasLost = false;
        // (gone and there again at once, over and over, is a pause like others)
        if (bLauncherAway && Away < HINT_AFTER)
            default.PauseUsed += AWAY_COST;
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
    // a match began meanwhile: nobody is moved in the middle of it
    if (!Mgr.bIsHost && (Mgr.bRejoinPlace || default.bNoSave) && !WaitsForHostLoad() && !Progress.Pending()
        && Match != None && Match.Running())
    {
        Mgr.LogMsg("rejoin: a match runs, staying where we are");
        Placed();
    }
    if (AwaitingPlace())
    {
        PlaceWait += dt;
        if (PlaceWait > BACK_WAIT_MAX || (default.bShortWait && PlaceWait > ANEW_WAIT_MAX))
        {
            Mgr.LogMsg("rejoin: the partner did not come in time, going on");
            Placed();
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

    HostIsBack();
    CountPause(dt);
    PauseTick();
    // (our world without the host's: see HostIsBack)
    if (!Mgr.bIsHost && default.bAlone && (Gone() || !default.bWasConnected))
        WentOn();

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

// Guest: we played on alone, and the host is there again: from now on we wait
// for each other as before. Its world stood still meanwhile, ours did not: we
// start its map anew, with its progress, beside it (paused until the last
// such start is long enough ago).
function HostIsBack()
{
    if (!BetweenWorlds() || !Mgr.bConnected || Gone() || Mgr.Player == None || !CoopExtMain(Mgr.Ext).Session.MayStartAnew())
        return;
    default.Returns++;
    default.bWentOn = false;
    Keep();
    CoopExtMain(Mgr.Ext).Session.JoinWorld("we played on without the host");
}

// Guest: our world is not the host's any more.
function WentOn()
{
    if (default.bWentOn || default.bLeft)
        return;
    default.bWentOn = true;
    Keep();
}

// Guest: the host is back, we are still in the world we went on in.
function bool BetweenWorlds()
{
    return !Mgr.bIsHost && default.bWentOn && !default.bAlone && !default.bLeft;
}

// Guest: not in the host's world yet (also while our map begins anew): a save
// made here now would not be the host's.
function bool OtherWorld()
{
    return !Mgr.bIsHost && (default.bWentOn || default.bNoSave);
}

// Guest: a host that goes and comes back over and over does not start us
// anew each time. Two worlds that differ are no co-op either: it ends here,
// both players are told.
function EndCoop()
{
    Mgr.LogMsg("rejoin: going on without the host, which is back in another world");
    default.bLeft = true;
    Keep();
    Mgr.DisconnectNow();
}

// A partner whose messages come and go (or who is back and never says they
// stand beside us) does not hold our game: these pauses are limited in all.
function CountPause(float dt)
{
    if (!Waiting())
        default.PauseUsed = FMax(0, default.PauseUsed - dt * PAUSE_BACK);
    else if (bAwaitPlaced || (!Gone() && !AwaitingFirstJoin() && !AwaitingPlace()))
        default.PauseUsed += dt;
    if (!default.bPauseSpent && default.PauseUsed >= PAUSE_POOL)
    {
        Mgr.LogMsg("rejoin: paused for "$Mgr.RemoteName$" long enough, going on");
        default.bPauseSpent = true;
        bAwaitPlaced = false;
        PauseKept = -PAUSE_KEEP;
    }
    else if (default.bPauseSpent && default.PauseUsed < PAUSE_POOL / 2)
    {
        default.bPauseSpent = false;
        PauseKept = -PAUSE_KEEP;
    }
    if (Abs(default.PauseUsed - PauseKept) >= PAUSE_KEEP)
    {
        PauseKept = default.PauseUsed;
        Keep();
    }
}

// The partner left, and does not come back into this game by itself.
function LeftForGood()
{
    // (what came just before their good-bye is no sign that they are back)
    LastRecv = Mgr.HeardCount;
    bRejoinPending = false;
    // (each time writes a file: at most one a second; their good-bye comes
    // several times)
    if (default.bLeft || LeftAt == Mgr.WallSeconds())
        return;
    LeftAt = Mgr.WallSeconds();
    default.bLeft = true;
    Keep();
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
            LeftForGood();
        }
        else if (n >= 4 && parts[3] == "AWAY" && default.bWasConnected && !default.bLeft)
        {
            // (else only real silence counts)
            if (!default.bPauseSpent)
                bLauncherAway = true;
            if (Mgr.MayPeerSay())
                Mgr.LogMsg("rejoin: our launcher says the partner is gone");
        }
        return true;
    }
    if (parts[2] == "BYE")
    {
        LeftForGood();
        return true;
    }
    if (parts[2] == "RJHERE")
    {
        if (n >= 8 && parts[3] == Mgr.MapName())
            PlaceBesidePartner(parts[4], parts[5], parts[6], parts[7]);
        // (we were somewhere else without them)
        else if (n >= 8 && !Mgr.bIsHost && default.bNoSave)
            Mgr.FollowPeerMap(parts[3]);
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
            // it does not load for us: its map anew instead
            if (n >= 4 && parts[3] == "anew" && CoopExtMain(Mgr.Ext).Session.MayStartAnew())
            {
                Mgr.bRejoinPlace = false;
                Mgr.SaveConfig();
                CoopExtMain(Mgr.Ext).Session.JoinWorld("the host does not load the save");
                return true;
            }
            // the host loaded it for us (not: both started from it)
            if (n >= 4 && parts[3] == "load" && CoopExtMain(Mgr.Ext) != None)
                CoopExtMain(Mgr.Ext).ShowAlways(MsgReload);
            // both games loaded the same one: it is that number here, too
            // (if we dropped out before their last one it is not: a new one
            // for both in a calm moment)
            if (n >= 5 && parts[3] == "load" && int(parts[4]) > 0)
                CoopExtMain(Mgr.Ext).Session.SetOwnSave(Clamp(int(parts[4]), 1, 0xFFFFFFF), true);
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
    if (Len(id) > 24 || !class'CoopManager'.static.SafeMapName(id) || Mgr.Player == None || (ReloadAskAt != 0 && !Mgr.WallPassed(ReloadAskAt, 1)))
        return;
    ReloadAskAt = Mgr.WallSeconds();
    // loaded it for them already
    if (id == default.LastReloadId)
    {
        Mgr.SendPeer("RJRELOADED|load|"$CoopExtMain(Mgr.Ext).Session.SaveNo);
        return;
    }
    // started from it ourselves (start point "last shared save")
    if (Mgr.bRejoinPlace || bPlacingFromSave)
    {
        Mgr.SendPeer("RJRELOADED");
        return;
    }
    if (!bAwaitPlaced)
    {
        // (we do not pause for them, or never noticed they were gone: no
        // load, they come into our world)
        PlacePartner();
        Mgr.SendPeer("RJRELOADED|anew");
        return;
    }
    // the last one was a moment ago: no load, they come into our world
    // (nor in the middle of a duel or match, nor without a save of our own)
    if (CoopExtMain(Mgr.Ext).Match.Playing() || !CoopExtMain(Mgr.Ext).Session.bHasSave
        || (default.LastReloadAt != 0 && !Mgr.WallPassed(default.LastReloadAt, RELOAD_EVERY * (1 << Clamp(default.Reloads - 1, 0, 5)))))
    {
        if (Mgr.MayPeerSay())
            Mgr.LogMsg("rejoin: "$Mgr.RemoteName$" came back: no load this time");
        Mgr.SendPeer("RJRELOADED|anew");
        return;
    }
    default.LastReloadAt = Mgr.WallSeconds();
    default.LastReloadId = id;
    default.Reloads++;
    Keep();
    Mgr.LogMsg("rejoin: "$Mgr.RemoteName$" came back from the shared save: loading it here too");
    bRejoinPending = false;
    bAwaitPlaced = false;
    Mgr.bRejoinPlace = true;
    Mgr.SaveConfig();
    Mgr.SendPeer("RJRELOADED|load|"$CoopExtMain(Mgr.Ext).Session.SaveNo);
    if (Mgr.Level.Pauser == PAUSER)
        Mgr.Level.Pauser = "";
    bPausedByUs = false;
    Mgr.Player.ConsoleCommand("LoadGame 0");
}

// Our game was started again (from the last shared save): stand beside
// the host, where they play on. Only after such a load (a running game is
// never moved), once; the host asks until we answer.
// Without a shared save: on the host's map, once its progress is here.
// The host's place comes with the message (their game is paused: no
// position updates meanwhile).
function PlaceBesidePartner(string sx, string sy, string sz, string syaw)
{
    local vector L, spot;
    local rotator R;
    local CoopExtCutscene Cut;

    if (Mgr.bIsHost)
        return;
    // not before our save is loaded (it sets our place), nor in a cutscene:
    // the host asks again
    if (Mgr.Player == None || Mgr.InCutscene() || Mgr.bChapterReload || Mgr.bRejoinLoad || !Mgr.bConnected)
        return;
    if (Progress.Pending() || BetweenWorlds() || OpeningAhead())
        return;
    if (!Mgr.bRejoinPlace && !default.bNoSave)
    {
        Mgr.SendPeer("RJOK");
        return;
    }
    if (Mgr.bDowned)
        return;
    // not before the host is at the shared save too (their place before
    // that is in another world)
    if (WaitsForHostLoad())
        return;
    L.X = class'CoopManager'.static.PeerFloat(sx, 1000000);
    L.Y = class'CoopManager'.static.PeerFloat(sy, 1000000);
    L.Z = class'CoopManager'.static.PeerFloat(sz, 1000000);
    R.Yaw = int(syaw) & 65535;
    Cut = CoopExtMain(Mgr.Ext).Cut;
    spot = Cut.SpotBeside(L, R);
    if ((Cut.MayPut(spot, None) && Cut.PutThere(spot)) || (Cut.MayPut(L, None) && Cut.PutThere(L)))
    {
        Mgr.Player.Velocity = vect(0,0,0);
        Mgr.LogMsg("rejoin: placed beside "$Mgr.RemoteName);
    }
    // the host asks again in a second
    else if (++PlaceTries < PLACE_TRIES)
        return;
    else
        Mgr.LogMsg("rejoin: no room beside "$Mgr.RemoteName$", going on where we are");
    PlaceTries = 0;
    Placed();
    Mgr.SendPeer("RJOK");
}

function Placed()
{
    Mgr.bRejoinPlace = false;
    Mgr.SaveConfig();
    default.bNoSave = false;
    default.bShortWait = false;
    Keep();
}

// Our game starts the host's map anew instead of loading a save (the host
// is at one we do not have): its progress, then our place beside it.
function FetchAll()
{
    Progress.bFetch = true;
    Progress.Keep();
    default.bNoSave = true;
    default.bShortWait = true;
    Keep();
}

// Host: the partner's game fetches everything, tell it our place after it
// (nobody waits for that; after a drop-out we do so anyway).
function PlacePartner()
{
    if (bRejoinPending)
        return;
    bRejoinPending = true;
    HereSent = 0;
    HereIn = 0;
}

// Joiner at the shared save, which the host has not loaded yet.
function bool WaitsForHostLoad()
{
    return Mgr.bRejoinPlace && !bReloadAcked;
}

// Paused while waiting. The ESC menu pauses and unpauses on its own; we
// pause again after it, and only take back our own pause.
function PauseTick()
{
    // (the common pause not in a cutscene: many actors destroyed while one
    // stands still hang the game, and the partner could cause that)
    if (Waiting() || (Session.Paused() && !Mgr.InCutscene()) || (Match != None && Match.Pauses()))
    {
        // (a save already asked for is written first, see JustPaused; one that
        // is never written does not keep our game running)
        if (!Mgr.Player.bQueuedToSaveGame)
            SaveSince = 0;
        else if (SaveSince == 0)
            SaveSince = Max(1, Mgr.WallSeconds());
        if (Mgr.Level.Pauser == "" && (SaveSince == 0 || Mgr.WallPassed(SaveSince, SAVE_TIME)))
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
    // (no session: we ended co-op ourselves)
    if (default.bLeft || default.bAlone || !Mgr.bSessionActive)
        return false;
    // (we load in a moment: not out of a pause)
    if (CoopExtMain(Mgr.Ext).Session.LoadWaits())
        return false;
    if (AwaitingFirstJoin() || AwaitingPlace() || BetweenWorlds())
        return true;
    if (!default.bWasConnected)
        return false;
    if (bAwaitPlaced || Gone())
        return true;
    // a partner who was here on this level: the first silence. After a common
    // load nobody plays on before the other one is there.
    return (bSeenHere || CoopExtMain(Mgr.Ext).Session.bWorldLoad) && Away >= FREEZE_AFTER && !default.bPauseSpent;
}

// Long enough to be a drop-out (not a level change or a short gap).
function bool Gone()
{
    return bLauncherAway || Away >= HINT_AFTER;
}

// Our game was started from a save to continue with the partner (joiner:
// back from a drop-out, or both: start point "last shared save"). After
// our cutscenes we wait (paused): the joiner until the host tells them
// their place, the host until the joiner is here.
function bool AwaitingPlace()
{
    if ((!Mgr.bRejoinPlace && !default.bNoSave) || Mgr.bChapterReload || Mgr.bRejoinLoad || Mgr.Player == None || Mgr.InCutscene())
        return false;
    if (OpeningAhead())
        return false;
    return Mgr.bIsHost || Mgr.bConnected;
}

// Guest: our map began anew. Its opening cutscenes come first, from where the
// map starts (they walk our figure from there); beside the host after them.
function bool OpeningAhead()
{
    if (Mgr.bIsHost || !default.bNoSave || Mgr.bRejoinPlace)
        return false;
    // (a loaded save is past them)
    if (OpeningAt == 0 && Mgr.Level.TimeSeconds > OPENING_LATE)
        return false;
    if (OpeningAt == 0 || Mgr.InCutscene() || Mgr.CutsceneHeld() || CoopExtMain(Mgr.Ext).Cut.AnyCutscenePlaying())
        OpeningAt = FMax(0.01, Mgr.Level.TimeSeconds);
    return Mgr.Level.TimeSeconds - OpeningAt < OPENING_AFTER;
}

// A new co-op game: nothing happens until the partner has joined for the
// first time (no cutscene, no enemy), so both start together. Their
// handshake arrives while we are paused (CoopLink ticks on).
function bool AwaitingFirstJoin()
{
    return Mgr.bSessionActive && !default.bWasConnected && !default.bLeft && !default.bAlone
        && FirstWait < FIRST_WAIT_MAX;
}

function bool Lost()
{
    return Waiting() && !bAwaitPlaced && !AwaitingPlace() && Gone();
}

function string HintText()
{
    if (!Waiting())
        return "";
    if (AwaitingFirstJoin())
        return FirstJoinText$" "$AloneHintText;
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

// ESC menu button, while waiting (not in the first short gap). In the guest's
// game it only ends the pauses: the host may still come back.
function bool MenuShowAlone()
{
    if (!Waiting())
        return Match != None && Match.Stuck();
    if (OnlyPlacing())
        return PlaceWait >= PLACE_BUTTON;
    return bAwaitPlaced || AwaitingPlace() || BetweenWorlds() || AwaitingFirstJoin() || Gone() || default.PauseUsed >= HINT_AFTER;
}

// Guest: the host is there, only our place beside it is still to come.
function bool OnlyPlacing()
{
    return !Mgr.bIsHost && AwaitingPlace() && !Gone();
}

function string AloneTip()
{
    if (Mgr.bIsHost && !Waiting() && Match != None && Match.GoOnLoads())
        return AloneButtonText$" - "$AloneLoadTipText;
    if (!Waiting() && Match != None && Match.GoOnLoads())
        return AloneButtonText$" - "$class'CoopManager'.static.StrReplace(AloneWatchTipText, "{name}", Mgr.RemoteName);
    if (!Mgr.bIsHost || !Waiting())
        return AloneButtonText;
    return AloneButtonText$" - "$class'CoopManager'.static.StrReplace(AloneTipText, "{name}", default.LastName);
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
    Reloads = default.Reloads;
    bNoSave = default.bNoSave;
    bShortWait = default.bShortWait;
    PauseUsed = default.PauseUsed;
    bPauseSpent = default.bPauseSpent;
    bWentOn = default.bWentOn;
    Returns = default.Returns;
    SaveConfig();
}

function PlayAlone()
{
    // (this one match only)
    if (!Waiting())
    {
        Match.GoOn();
        return;
    }
    // (the host is there, but we stay in our world)
    if (BetweenWorlds() && !Gone())
    {
        EndCoop();
        return;
    }
    // (this one wait only)
    if (OnlyPlacing())
    {
        Mgr.LogMsg("rejoin: not waiting for our place");
        Placed();
        return;
    }
    default.bAlone = true;
    Keep();
    bRejoinPending = false;
    if (Mgr.bIsHost)
        Mgr.SendLauncher("SOLO");
    Mgr.ShowMsg(MsgAlone);
    Mgr.LogMsg("rejoin: playing on alone");
}
