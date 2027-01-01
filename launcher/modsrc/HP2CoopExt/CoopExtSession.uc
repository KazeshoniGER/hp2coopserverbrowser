//================================================================================
// CoopExtSession - the host decides when both games load, save, change the
// map or pause; and its rules (difficulty) count for both.
//
// The guest's game never does one of these by itself while connected. What
// the game wants (a death, an exit, a save book, a menu) becomes a request
// with a number for its kind: HQASK|kind|map. The host checks it against its
// own game and answers with a go for both (HQGO|kind|world|map) or a no
// (HQNO|kind). The host's own wish goes out as the same go, right before its
// game does it.
//
// The state of the story goes along with every map change, and with the
// repeated HQWORLD: a map decides at its start by this state who is there and
// which cutscenes play. Some maps start themselves again (a challenge once
// more, a cutscene that goes on in the same place); the guest does, too.
//
// Every load and map change of the host has a number (WorldNo), kept across
// loads and told after every connection (HQWORLD). A guest that missed a go
// sees the other number and catches up, so the two never stay in different
// worlds. Every save has a number, too (SaveNo; the guest: OwnSave, what lies
// in its slot). A load finds the guest without that save: it starts the map
// anew instead, with the host's progress, beside the host (as a joiner whose
// game was started again). Numbers that stay different: the guest asks for
// a new save for both. A request without an answer is asked again a few times, then
// dropped: nothing waits forever.
//
// What only the guest's game says (its place, its death) may be made up. So
// its place counts only if it walked there, and after WORDS loads or map
// changes for such a reason within MANY_IN seconds the host has the last
// word: it goes through the exit itself, or is unconscious as well.
//
// Alone (no partner connected) everything is as in the game without co-op.
//================================================================================

class CoopExtSession extends Object
  config(HP2Coop);

const K_LOAD = 1;
const K_SAVE = 2;
const K_TRAVEL = 3;
const K_PAUSE = 4;            // map field: "1" on, "0" off
const KINDS = 5;

const ASK_AGAIN = 5;          // seconds without an answer
const ASK_TIMES = 6;
const OWED_EVERY = 20;        // an exit at the end of a cutscene: asked again after a no
const LOAD_EVERY = 10;        // between two loads the partner causes
const FOLLOW_EVERY = 3;       // guest: ... the host's own; it may die again soon
const FOLLOW_MANY = 20;       // ... after many of them
const TRAVEL_EVERY = 20;      // between two map changes the guest causes
const MANY_IN = 300;          // more than MANY of them in this time ...
const MANY = 6;
const FOLLOWS_IN = 1800;      // a host that makes us load more often than FOLLOWS_MOST in this time ...
const FOLLOWS_MOST = 50;      // ... plays on alone
const MANY_WAIT = 30;         // ... and each one waits this long: no endless reloading
const AGREED_FOR = 60;        // seconds: our vote for a duel counts
const WORDS = 3;              // loads (and map changes) on the guest's word alone, in MANY_IN
const CUT_WAIT_MAX = 120;     // a map change asked for waits for our cutscene; dropped after this
const EXIT_CUT_WAIT = 20;     // ... for one that leads out, at most this long
const PROOF_WAIT = 3;         // a load: the guest's death may arrive after its request
const NO_PROOF_WAIT = 20;     // an exit the guest is not seen at, nor its cutscene here ...
const NO_PROOF_AGE = 60.0;    // ... and never at the start of a level
const EXIT_REACH = 600.0;     // the guest's figure beside an exit, its trigger or a desk
const WALK_SPEED = 1500.0;    // faster than this (and further than WALK_JUMP) is no walking
const WALK_JUMP = 300.0;
const JUMPS = 6;              // so many jumps its game may make (To partner, cutscenes, doors) ...
const JUMP_BACK = 20.0;       // ... one comes back in so many seconds; after more its place counts for nothing
const LOOK_EVERY = 0.5;
const ANEW_EVERY = 120;       // guest: the map anew at most once in this time
const AGAIN_MANY = 3;         // ... after so many in ANEW_EVERY at the host's word
const ANEW_NO_SAVE = 30;      // ... while there is no save to load instead
const CALM_FOR_SAVE = 1200.0; // no enemy this near when the saves are made equal
const CALM_FOR_QUICK = 600.0; // ... a save one of us asked for: and in sight
const KEEP_EVERY = 2.0;       // guest: the host's numbers go to the disk at most this often
const SAVE_JUST_DONE = 5;     // two requests for the same save (both games run the script)
const SAVE_WAIT = 5;          // a load waits so long for the guest's copy of the save ...
const SAVE_FRESH = 30;        // ... that was made less than this ago
const UNPAUSE_WAIT = 3;       // guest: a load waits so long for the end of a pause
const SAME_SAVE = 30;         // both games save by themselves (cutscene, level start): one save
const HEAL_AFTER = 30;        // the saves differ this long: a new one for both
const HEAL_SOON = 3;          // ... we just came into the host's world
const HEALTH_ANEW = 30;       // unconscious, and the map starts anew
const PAUSE_MAX = 600;        // a common pause ends by itself
const PAUSE_COUNT = 20;       // ... at most this many for each player
const PAUSE_REST = 2;         // ended by us, the partner's next one not before this
const PAUSE_SPAN = 600;       // ... in this time
const WORLD_EVERY = 10.0;     // the host repeats world number and rules
const WORLD_WAIT = 3.0;       // guest: ... waits for it at most this long after a break
const STORY_LOOKS = 2;        // the story differs so often in a row: ours is wrong
const STORY_STEP = 20;        // ... or it is this far off: the map anew, too
const STORY_EVERY = 10;       // seconds between two such corrections
const STORY_ANEW = 60.0;      // ... and the map has only just started: again, with the right one

var CoopManager Mgr;
var CoopExtCutscene Cut;
var CoopExtSave Save;
var CoopExtMatch Match;

// Across loads (our package starts over with each level): HP2Coop.ini, which
// the launcher writes fresh at every game start.
var config int WorldNo;       // the host's loads and map changes so far; 0: not known (a joiner started again)
var config int SaveNo;        // host: number of its last save
var config int OwnSave;       // guest: the host's number of the save in our slot, -1: another one
var config bool bWorldLoad;   // the last one was a load
var config int LoadedAt, LoadSpanAt, LoadsInSpan;          // wall clock of the last load the partner caused; their number since ...
var config int FollowSpanAt, FollowsInSpan;                // guest: the same over a longer time (FOLLOWS_MOST)
var config int TraveledAt, TravelSpanAt, TravelsInSpan;    // host: the same for map changes the guest caused
var config bool bUnsure;      // guest: the slot may hold an older one than OwnSave (we came back with it)
var config bool bHasSave;     // the slot holds a save of this game (else an old one of another)
var config int LoadWords, TravelWords;                     // host: those on the guest's word alone
var int StoryAt;              // guest: wall clock of the last correction of the story
var config int AnewAt;        // guest: wall clock of the last map started anew
var config int AgainAt, AgainNo;                           // guest: the host's map started again so often since then
var config int PauseSpanAt, OwnPauses, PeerPauses;         // pauses since then, by who asked

var int WishAt[5], WishTries[5];   // guest: open requests, 0: none
var string WishMap[5];
var bool bExitOwed;           // guest: a cutscene of ours ended at an exit
var int OwedAt;               // ... and the host said no then: asked again later
var int DueAt[5];             // host: requests to be done; guest: a load to be done
var string DueMap[5];
var string AgreedMap;         // host: the duel we voted for ...
var int AgreedAt;             // ... then
var int AdvancedAt;           // host: we load or leave this map already
var int SavedAt;              // host: our last save, 0: none on this map
var bool bAutoSave;           // host: that one was made by the game itself, in both games
var int GuestSave;            // host: the save the guest has said it holds
var bool bTellSaved;          // host: "saved for both" is still to be said
var bool bLoadSent;           // guest: we told the engine to load
var int LoadAt;               // host: our load waits for the guest's save since
var bool bToldHere;           // guest: the launcher knows that our game is through the load
var int PendingNo;            // guest: number of the save to be made
var bool bPendingAuto;
var int LastNo;               // guest: the last number that came into our slot
var int AutoNoAt;             // guest: ... for a save the game makes by itself, and ours is still to come
var int AutoOpenAt;           // guest: made one by ourselves then, the host's number is to come
var int DifferSince;          // guest: our slot holds another save since
var bool bHealedSoon;         // ... and asked early on this level (once)
var int DueSave;              // guest: the save the host loads
var int StoryOff;             // guest: so often in a row the host's story was not ours
var bool bWorldTold;          // guest: the host's number has come since the connection (or level) began ...
var bool bOtherWorld;         // guest: it was another number than ours (we could not follow yet)
var float WorldAskedAt;       // ... then
var bool bUnkept;             // guest: numbers not on the disk yet
var float KeptAt;
var bool bPeerSeen;           // host: the guest's figure is on this map ...
var vector PeerLast;          // ... there, a moment ago
var float PeerLastAt, PeerJumpAt;
var int PeerJumps;            // all of them, also those to us
var float JumpTokens, JumpTokensAt, DoubtAt;
var float ExitLookAt;
var float SaveLookAt;          // ... and for enemies near, before a save they want
var float PeerSlack;          // ... may have moved so far more than walking
var int PeerRecv;
var string AskHostText, GuestWantsText;
var float WorldIn;
var float LookIn;
var int PauseEndedAt;         // when we ended one
var int PauseAskedAt;         // our menu's last wish
var int PauseUntil;           // wall clock, 0: no common pause
var bool bMenuWas;            // our menu was open a frame ago
var bool bSceneWas;           // a cutscene ran a frame ago
var int LooseAt;              // our game goes on in spite of the common pause, or without its menu, since
var bool bMenuGiven;          // ... opened here for this pause already
var bool bMenuAsked;          // our menu asked for a pause
var string PauseHintText;

function Init(CoopManager m)
{
    Mgr = m;
    PauseHintText = Mgr.Text("PauseHintText");
    AskHostText = Mgr.Text("MsgAskHost");
    GuestWantsText = Mgr.Text("MsgGuestWants");
}

function LevelReset()
{
    local int i;

    for (i = 0; i < KINDS; i++)
    {
        WishAt[i] = 0;
        DueAt[i] = 0;
    }
    AgreedAt = 0;
    AdvancedAt = 0;
    bToldHere = false;
    LoadAt = 0;
    bTellSaved = false;
    bExitOwed = false;
    OwedAt = 0;
    // (SavedAt, bAutoSave, AutoNoAt and AutoOpenAt stay: we are new in every
    // level, the game starts one twice, and saves in between)
    PendingNo = 0;
    if (AutoOpenAt == 0)
        LastNo = OwnSave;
    DifferSince = 0;
    bHealedSoon = false;
    bPeerSeen = false;
    JumpTokens = JUMPS;
    JumpTokensAt = 0;
    DoubtAt = -1000;
    KeptAt = -100;
    PauseUntil = 0;
    PauseEndedAt = 0;
    bMenuWas = MenuOpen();
    bMenuGiven = false;
    bMenuAsked = false;
    WorldIn = 0;
    bWorldTold = false;
    bOtherWorld = false;
    WorldAskedAt = Mgr.Level.TimeSeconds;
}

// Is our world the host's? After it has loaded, ours is an old one until we
// have loaded, too: nothing of it goes to them.
function bool SameWorld()
{
    return !OldWorld() && (Mgr.bIsHost || bWorldTold || Mgr.Level.TimeSeconds - WorldAskedAt > WORLD_WAIT);
}

// Guest: ours is surely not the host's any more, and goes in a moment.
function bool OldWorld()
{
    return !Mgr.bIsHost && (DueAt[K_LOAD] != 0 || bOtherWorld || Mgr.PendingFollowMap != "");
}

// The connection started over: say again where we are. What a guest asked
// for before is not done any more (it asks again).
function LinkReset()
{
    local int i;

    WorldIn = 0;
    bWorldTold = false;
    WorldAskedAt = Mgr.Level.TimeSeconds;
    bPeerSeen = false;
    if (Mgr.bIsHost)
        for (i = 0; i < KINDS; i++)
            DueAt[i] = 0;
    else if (OwnSave > 0 && !bUnsure)
        Mgr.SendPeer("HQHAVE|"$OwnSave);
}

// Guest: a load is due. Until then our game must not stand still: the engine
// may crash if it loads while paused.
function bool LoadWaits()
{
    return !Mgr.bIsHost && DueAt[K_LOAD] != 0;
}

// Host: does the guest have our last save by now? (Not one of long ago: it
// comes no more.)
function bool BothSaved()
{
    if (Mgr.Player.bQueuedToSaveGame)
        return Mgr.WallPassed(LoadAt, SAVE_WAIT);
    return !Mgr.bConnected || GuestSave == SaveNo || SavedAt == 0 || Mgr.WallPassed(SavedAt, SAVE_FRESH) || Mgr.WallPassed(LoadAt, SAVE_WAIT);
}

function Keep()
{
    default.WorldNo = WorldNo;
    default.SaveNo = SaveNo;
    default.OwnSave = OwnSave;
    default.bHasSave = bHasSave;
    default.bUnsure = bUnsure;
    default.bWorldLoad = bWorldLoad;
    default.LoadedAt = LoadedAt;
    default.LoadSpanAt = LoadSpanAt;
    default.LoadsInSpan = LoadsInSpan;
    default.FollowSpanAt = FollowSpanAt;
    default.FollowsInSpan = FollowsInSpan;
    default.TraveledAt = TraveledAt;
    default.TravelSpanAt = TravelSpanAt;
    default.TravelsInSpan = TravelsInSpan;
    default.LoadWords = LoadWords;
    default.TravelWords = TravelWords;
    default.AnewAt = AnewAt;
    default.AgainAt = AgainAt;
    default.AgainNo = AgainNo;
    default.PauseSpanAt = PauseSpanAt;
    default.OwnPauses = OwnPauses;
    default.PeerPauses = PeerPauses;
    bUnkept = false;
    KeptAt = Mgr.Level.TimeSeconds;
    SaveConfig();
}

// ---------------------------------------------------------------------------
// What our own game wants (CoopHarry). True: not now, the host is asked.
// ---------------------------------------------------------------------------

function bool CatchLoad()
{
    // (the load key again while the save still loads: the engine would begin
    // a second load and drop it, and the partner would find nobody)
    if (Mgr.bSessionActive && Mgr.JustReady())
        return true;
    if (Mgr.bIsHost)
    {
        // (HostTick does it once the guest's save is there)
        if (LoadAt == 0)
            LoadAt = Max(1, Mgr.WallSeconds());
        if (!BothSaved())
            return true;
        LoadAt = 0;
        Advance(K_LOAD, Mgr.MapName());
    }
    if (Mgr.bIsHost || !Mgr.bConnected)
    {
        if (bHasSave || !Mgr.bSessionActive)
        {
            // (the link is down: our world is not the host's any more)
            if (!Mgr.bIsHost && Mgr.bSessionActive)
                CoopExtMain(Mgr.Ext).Rejoin.WentOn();
            return false;
        }
        Mgr.LogMsg("session: no save in this game yet, the map starts anew");
        MapAnew("");
        return true;
    }
    // (the host's load is on its way already)
    if (DueAt[K_LOAD] == 0)
        Ask(K_LOAD, Mgr.MapName());
    return true;
}

function bool CatchTravel(string map)
{
    local int owed;

    // the main menu: we leave the game, the partner stays
    if (!Mgr.KnownMap(map))
        return false;
    // (which match: both games go to the same one)
    if (map ~= "Quidditch" && (Mgr.bIsHost || !(Mgr.PendingFollowMap ~= map)))
        CoopExtMain(Mgr.Ext).Progress.TellMatch();
    if (Mgr.bIsHost)
    {
        // the guest's refused cutscene to this very exit first: it changes
        // the story and leaves by itself (held only if it really plays)
        owed = Cut.OwesExitTo(map);
        if (owed >= 0 && Cut.PlayOwed(owed, true))
            return true;
        if (Cut.PeerCutTookUs())
            CountTravel(true);
        Advance(K_TRAVEL, map);
        Match.MapLeft();
        return false;
    }
    if (!Mgr.bConnected)
        return false;
    // the host went there already: after it, no need to ask
    if (Mgr.PendingFollowMap ~= map)
    {
        Mgr.bFollowAsked = true;
        if (bUnkept)
            Keep();
        return true;
    }
    // (a cutscene plays once: its exit has to work in the end)
    // (some let Harry go before they fire it)
    bExitOwed = bExitOwed || Mgr.InCutscene() || Cut.ExitCutPlays();
    Ask(K_TRAVEL, map);
    return true;
}

function bool CatchSave()
{
    if (Mgr.bIsHost)
    {
        // (the game itself, in both games: in a scene, or as a map is entered)
        HostSaved(Mgr.InCutscene() || Save.bLevelStart);
        return false;
    }
    // a cutscene script saves in both games at the same place
    if (!Mgr.bConnected || Mgr.InCutscene())
    {
        GuestSaved(Save.bSavePending && Save.bPeerSave);
        // (one save had the host's number: no second one comes)
        if (Save.bSavePending && Save.bPeerSave)
            AutoNoAt = 0;
        Save.Done();
        return false;
    }
    Ask(K_SAVE, Mgr.MapName());
    return true;
}

// Host: our game loads or changes the map right now. The go leaves with the
// last words of this level's link (CoopLink.LastWords).
function Advance(int kind, string map)
{
    // (the game says it every 0.1 s until it happens)
    if (AdvancedAt != 0 && !Mgr.WallPassed(AdvancedAt, ASK_AGAIN))
        return;
    AdvancedAt = Max(1, Mgr.WallSeconds());
    WorldNo = Max(1, (WorldNo + 1) & 0xFFFFFFF);
    bWorldLoad = (kind == K_LOAD);
    Keep();
    // points of the guest still waiting (a load takes them back)
    if (kind == K_TRAVEL)
        CoopExtMain(Mgr.Ext).Progress.BookGain();
    Mgr.LogMsg("session: world "$WorldNo$", kind "$kind$" "$map);
    if (Mgr.bConnected)
        Mgr.SendPeer("HQGO|"$kind$"|"$WorldNo$"|"$map$"|"$SaveNo$"|"$StorySaid());
}

// Host: a save is made here, the guest makes the same. bAuto: the guest's
// game makes it by itself, too.
function HostSaved(bool bAuto)
{
    SavedAt = Max(1, Mgr.WallSeconds());
    bAutoSave = bAuto;
    SaveNo = Max(1, (SaveNo + 1) & 0xFFFFFFF);
    bHasSave = true;
    Keep();
    if (Mgr.bConnected)
        TellSave();
}

function TellSave()
{
    Mgr.SendPeer("HQGO|"$K_SAVE$"|"$SaveNo$"|"$Mgr.MapName()$"|"$int(bAutoSave));
}

// Guest: a save is made here right now. bNumbered: the one the host told.
function GuestSaved(bool bNumbered)
{
    if (bNumbered)
    {
        SetOwnSave(PendingNo);
        CoopExtMain(Mgr.Ext).Rejoin.bCameAnew = false;
        AutoNoAt = 0;
        // (made together with our level start: no second one comes)
        if (bPendingAuto && !Save.bMerged)
            AutoNoAt = Max(1, Mgr.WallSeconds());
        return;
    }
    // the game's own one, a moment after the host's
    if (AutoNoAt != 0 && !Mgr.WallPassed(AutoNoAt, SAME_SAVE))
    {
        AutoNoAt = 0;
        return;
    }
    // (our map began anew: the host's one is of another moment)
    if (!CoopExtMain(Mgr.Ext).Rejoin.bCameAnew)
        AutoOpenAt = Max(1, Mgr.WallSeconds());
    SetOwnSave(-1);
}

function SetOwnSave(int no, optional bool bMaybeOlder)
{
    if (no > 0 && !bMaybeOlder && !Mgr.bIsHost)
        Mgr.SendPeer("HQHAVE|"$no);
    if (no > 0)
    {
        LastNo = no;
        AutoOpenAt = 0;
        DifferSince = 0;
    }
    if (no == OwnSave && bHasSave && bUnsure == bMaybeOlder)
        return;
    OwnSave = no;
    bUnsure = bMaybeOlder;
    bHasSave = true;
    Keep();
}

function bool AutoOpen()
{
    return AutoOpenAt != 0 && !Mgr.WallPassed(AutoOpenAt, SAME_SAVE);
}

// Guest: the host made save number no.
function TakeSaveNo(int no, bool bAuto)
{
    if (CoopExtMain(Mgr.Ext).Rejoin.OtherWorld())
        return;
    if (no == OwnSave)
    {
        // (the quick save we asked for: made a moment ago already)
        if (Save.QuickAt != 0 && !Save.bSavePending)
        {
            Save.Done();
            Mgr.ShowMsg(Save.MsgQuickSaved);
        }
        return;
    }
    // the one our game has just made by itself
    if (bAuto && AutoOpen() && no != LastNo)
    {
        SetOwnSave(no);
        return;
    }
    PendingNo = no;
    bPendingAuto = bAuto;
    Save.PeerSave();
}

// Guest: the host's last save is still not the one in our slot (it could not
// be made here, or a scene saved in our game alone).
function CompareSaves(int no, bool bAuto)
{
    local bool bSoon;

    if ((no == OwnSave && !bUnsure) || CoopExtMain(Mgr.Ext).Rejoin.OtherWorld() || Mgr.bRejoinPlace)
    {
        DifferSince = 0;
        return;
    }
    if (bAuto && AutoOpen() && no != LastNo)
    {
        SetOwnSave(no);
        return;
    }
    bSoon = !bHealedSoon && (bUnsure || CoopExtMain(Mgr.Ext).Rejoin.bCameAnew);
    if (DifferSince == 0)
        DifferSince = Max(1, Mgr.WallSeconds());
    else if ((Mgr.WallPassed(DifferSince, HEAL_AFTER) || (bSoon && Mgr.WallPassed(DifferSince, HEAL_SOON)))
        && !Save.bSavePending && !Mgr.InCutscene() && Calm())
    {
        bHealedSoon = true;
        DifferSince = Max(1, Mgr.WallSeconds());
        Ask(K_SAVE, Mgr.MapName());
    }
}

// No boss, no enemy near one of us, nobody nearly unconscious: a save nobody
// asked for must not replace a good one in the middle of a fight. (Until
// then a load of the host's starts the map anew for us, see LoadNow.)
// bAsked: one of us did ask, only what is about to hit us counts.
function bool Calm(optional bool bAsked)
{
    local HChar c;

    if (Match.Running() || Mgr.Player.Director != None || Mgr.bDowned || Mgr.bRemoteDowned
        || Mgr.MyHudHealth(false) * 10 < Mgr.MyHudHealth(true) * 3
        || (Mgr.RHudHealth >= 0 && Mgr.RHudHealth * 10 < Mgr.RHudHealthMax * 3))
        return false;
    foreach Mgr.AllActors(class'HChar', c)
        if (c.IsA('baseBoss') || (class'CoopExtFoes'.static.IsFoe(c) && !c.bHidden
            && (Threatens(c, Mgr.Player.Location, bAsked) || (Mgr.bConnected && Threatens(c, Mgr.RLoc, bAsked)))))
            return false;
    return true;
}

function bool Threatens(HChar c, vector at, bool bAsked)
{
    if (!bAsked)
        return VSize(c.Location - at) < CALM_FOR_SAVE;
    return VSize(c.Location - at) < CALM_FOR_QUICK && Mgr.Player.FastTrace(c.Location, at);
}

// Loads and map changes the partner causes: some seconds apart; after many
// of them much longer.
function bool LoadDue()
{
    local int every;

    if (DueAt[K_LOAD] == 0)
        return false;
    every = Spacing(LOAD_EVERY, LoadSpanAt, LoadsInSpan);
    if (!Mgr.bIsHost)
    {
        if (every == MANY_WAIT && !CoopExtMain(Mgr.Ext).LoadVote.bAgreed)
            every = FOLLOW_MANY;
        else
            every = FOLLOW_EVERY;
        // not ours, the map anew was a moment ago, and none made here yet
        if (!MayStartAnew() && (!bHasSave || ((bUnsure || DueSave != OwnSave) && Save.bLevelStart)))
            return false;
    }
    return Mgr.WallPassed(LoadedAt, every);
}

function int Spacing(int every, int spanAt, int inSpan)
{
    if (inSpan >= MANY && !Mgr.WallPassed(spanAt, MANY_IN))
        return MANY_WAIT;
    return every;
}

function CountLoad(bool bWord)
{
    DueAt[K_LOAD] = 0;
    LoadedAt = Mgr.WallSeconds();
    if (Mgr.WallPassed(LoadSpanAt, MANY_IN))
    {
        LoadSpanAt = LoadedAt;
        LoadsInSpan = 0;
        LoadWords = 0;
    }
    // (one both voted for never counts as too many)
    if (!CoopExtMain(Mgr.Ext).LoadVote.bAgreed)
    {
        LoadsInSpan++;
        CountFollow();
    }
    if (bWord)
        LoadWords++;
    Keep();
}

function CountFollow()
{
    if (Mgr.WallPassed(FollowSpanAt, FOLLOWS_IN))
    {
        FollowSpanAt = Mgr.WallSeconds();
        FollowsInSpan = 0;
    }
    FollowsInSpan++;
}

function bool FollowSlowly()
{
    return FollowsInSpan > FOLLOW_MANY && !Mgr.WallPassed(FollowSpanAt, FOLLOWS_IN);
}

// Guest: the host leads us to another map (we did not ask for it). Not from
// map to map without end.
function bool MayFollow()
{
    CountFollow();
    Keep();
    if (FollowsInSpan <= FOLLOWS_MOST)
        return true;
    CoopExtMain(Mgr.Ext).Rejoin.EndCoop();
    return false;
}

// The cutscene the guest waits for plays now and has the exit itself.
function DropTravel()
{
    DueAt[K_TRAVEL] = 0;
}

function CountTravel(bool bWord)
{
    DueAt[K_TRAVEL] = 0;
    TraveledAt = Mgr.WallSeconds();
    if (Mgr.WallPassed(TravelSpanAt, MANY_IN))
    {
        TravelSpanAt = TraveledAt;
        TravelsInSpan = 0;
        TravelWords = 0;
    }
    TravelsInSpan++;
    if (bWord)
        TravelWords++;
    Keep();
}

// ---------------------------------------------------------------------------
// Guest: requests
// ---------------------------------------------------------------------------

function Ask(int kind, string map)
{
    // (the game asks for a load again every 0.1 s while dead)
    if (WishAt[kind] != 0 && WishMap[kind] ~= map)
        return;
    WishMap[kind] = map;
    WishTries[kind] = 0;
    SendWish(kind);
}

function AskSave()
{
    Ask(K_SAVE, Mgr.MapName());
}

// Guest: the save asked for is not wanted any more.
function DropSaveWish()
{
    WishAt[K_SAVE] = 0;
}

function SendWish(int kind)
{
    WishAt[kind] = Max(1, Mgr.WallSeconds());
    WishTries[kind]++;
    Mgr.LogMsg("session: asking the host, kind "$kind$" "$WishMap[kind]);
    Mgr.SendPeer("HQASK|"$kind$"|"$WishMap[kind]);
}

function WishTick()
{
    local int i;

    for (i = 1; i < KINDS; i++)
    {
        if (WishAt[i] == 0 || !Mgr.WallPassed(WishAt[i], ASK_AGAIN))
            continue;
        if (WishTries[i] < ASK_TIMES)
        {
            if (Mgr.bConnected)
                SendWish(i);
        }
        else
        {
            WishAt[i] = 0;
            Refused(i);
        }
    }
}

// The host said no, or nothing at all.
function Refused(int kind)
{
    local SleepingGoyle g;
    local bool bCaught;

    Mgr.LogMsg("session: the host does not do it, kind "$kind);
    // our death alone starts nothing again: unconscious, the partner can
    // revive us (the same when Goyle caught us)
    if (Mgr.Player == None)
        return;
    if (kind == K_TRAVEL)
        Mgr.ShowMsg(AskHostText, Mgr.RemoteName, WishMap[kind]);
    if (kind == K_TRAVEL && bExitOwed)
        OwedAt = Max(1, Mgr.WallSeconds());
    if (kind != K_LOAD)
        return;
    if (Mgr.bDowned)
    {
        // (both were unconscious, and the host is up again)
        if (Mgr.Player.IsInState('stateDead'))
        {
            Mgr.Player.bCoopDeath = false;
            Mgr.Player.bHarryKilled = false;
            Mgr.Player.GotoState('stateCoopDowned');
            CoopExtMain(Mgr.Ext).Cut.RestartAt = 0;
        }
        return;
    }
    foreach Mgr.AllActors(class'SleepingGoyle', g)
        bCaught = bCaught || g.IsInState('stateBustHarry');
    if (bCaught || Mgr.Player.IsInState('stateDead'))
    {
        Mgr.OnDowned(false);
        Mgr.Player.GotoState('stateCoopDowned');
    }
}

// ---------------------------------------------------------------------------
// Both, every frame (also while paused)
// ---------------------------------------------------------------------------

function Tick(float dt)
{
    if (Mgr.Player == None)
        return;
    if (Mgr.bIsHost)
        HostTick(dt);
    else
    {
        if (!bToldHere)
        {
            bToldHere = true;
            Mgr.SendLauncher("LOADED");
        }
        WishTick();
        if (OwedAt != 0 && Mgr.bConnected && Mgr.WallPassed(OwedAt, OWED_EVERY))
        {
            OwedAt = 0;
            Ask(K_TRAVEL, WishMap[K_TRAVEL]);
        }
        if (bUnkept && Mgr.Level.TimeSeconds - KeptAt > KEEP_EVERY)
            Keep();
        // a load the host told us about, once it is not too soon
        if (LoadDue() && !Mgr.JustReady() && ((!Mgr.JustPaused() && !Mgr.Player.bQueuedToSaveGame) || Mgr.WallPassed(DueAt[K_LOAD], UNPAUSE_WAIT)))
        {
            CountLoad(false);
            if (FollowsInSpan > FOLLOWS_MOST)
            {
                CoopExtMain(Mgr.Ext).Rejoin.EndCoop();
                return;
            }
            LoadNow();
            return;
        }
    }
    PauseEnd();
    MenuTick();
    // no typed cheats and debug keys: they would change one game only
    if (Mgr.bConnected && Mgr.Player.Player != None && HPConsole(Mgr.Player.Player.Console) != None)
        HPConsole(Mgr.Player.Player.Console).bDebugMode = false;
}

function HostTick(float dt)
{
    WatchPeer();
    if (LoadAt != 0 && BothSaved())
    {
        Mgr.Player.ConsoleCommand("LoadGame 0");
        return;
    }
    if (bTellSaved && (GuestSave == SaveNo || !Mgr.bConnected))
    {
        bTellSaved = false;
        Mgr.ShowMsg(Save.MsgQuickSaved);
    }
    // (the searches in both cost time: not every frame)
    LookIn -= dt;
    if (LookIn <= 0 && (DueAt[K_LOAD] != 0 || DueAt[K_TRAVEL] != 0))
    {
        LookIn = LOOK_EVERY;
        if (DoLoad() || DoTravel())
            return;
    }
    WorldIn -= dt;
    if (WorldIn <= 0 && Mgr.bConnected)
    {
        WorldIn = WORLD_EVERY;
        Mgr.SendPeer("HQWORLD|"$WorldNo$"|"$int(bWorldLoad)$"|"$int(Mgr.Player.Difficulty)$"|"$int(Mgr.Level.Game.Difficulty)
            $"|"$SaveNo$"|"$int(bAutoSave && SavedAt != 0)$"|"$Mgr.MapName()$"|"$StorySaid()$"|"$int(Mgr.InCutscene()));
    }
}

// Host: has the guest's figure walked to where it is? A jump makes its place
// no reason for a while (beside us it is: we brought it, or it came to us).
function WatchPeer()
{
    local float t, d;

    if (Mgr.RemoteMap != Mgr.MapName())
    {
        bPeerSeen = false;
        return;
    }
    if (PeerRecv == Mgr.RecvCount && bPeerSeen)
        return;
    PeerRecv = Mgr.RecvCount;
    t = Mgr.Level.TimeSeconds;
    // (what a step has over WALK_SPEED is taken from the slack, so many small
    // jumps are one, too)
    if (!bPeerSeen)
        PeerSlack = WALK_JUMP;
    else
    {
        d = VSize(Mgr.RLoc - PeerLast);
        PeerSlack = FMin(PeerSlack, WALK_JUMP) + WALK_SPEED * (t - PeerLastAt) - d;
    }
    if (bPeerSeen && PeerSlack < 0)
        PeerJumps++;
    if (VSize(Mgr.RLoc - Mgr.Player.Location) > EXIT_REACH && (!bPeerSeen || PeerSlack < 0))
    {
        PeerJumpAt = t;
        JumpTokens = FMin(JUMPS, JumpTokens + (t - JumpTokensAt) / JUMP_BACK);
        JumpTokensAt = t;
        if (JumpTokens >= 1)
            JumpTokens -= 1;
        else
            DoubtAt = t;
    }
    else if (!bPeerSeen)
        PeerJumpAt = t - NO_PROOF_WAIT;
    bPeerSeen = true;
    PeerSlack = FMax(PeerSlack, 0);
    PeerLast = Mgr.RLoc;
    PeerLastAt = t;
}

// Host: the load the guest asked for. True: done.
function bool DoLoad()
{
    local int why;

    if (DueAt[K_LOAD] == 0)
        return false;
    why = MayLoad();
    if (why == 0 || (why == 1 && !OnWord(LoadWords, LoadSpanAt)))
    {
        if (Mgr.WallPassed(DueAt[K_LOAD], PROOF_WAIT))
            Refuse(K_LOAD);
        return false;
    }
    if (!LoadDue() || LoadAt != 0 || Mgr.JustReady())
        return false;
    CountLoad(why == 1);
    Match.MapLeft();
    Mgr.Player.ConsoleCommand("LoadGame 0");
    return true;
}

// One more on the guest's word alone? After some of them the host decides.
function bool OnWord(int soFar, int spanAt)
{
    return soFar < WORDS || Mgr.WallPassed(spanAt, MANY_IN);
}

function bool WordsSpent()
{
    return !OnWord(TravelWords, TravelSpanAt);
}

function TellRefusedCut()
{
    if (Mgr.MayPeerSay())
        Mgr.LogMsg("session: refused, the guest's cutscene through an exit");
}

// Host: a cutscene the guest started here goes through an exit. True: counted.
function bool MayGoOnWord()
{
    if (WordsSpent())
    {
        TellRefusedCut();
        return false;
    }
    Mgr.LogMsg("session: the guest's cutscene goes through an exit");
    CountTravel(true);
    return true;
}

// Host: our own yes to the duel the guest buys: as if we went there ourselves.
function Agree(int rank)
{
    if (!Mgr.bIsHost || rank < 1 || rank > 10)
        return;
    AgreeTo("Duel"$Right("0"$rank, 2));
}

function AgreeTo(string map)
{
    if (!Mgr.bIsHost)
        return;
    AgreedMap = map;
    AgreedAt = Max(1, Mgr.WallSeconds());
}

function bool Agreed(string map)
{
    return AgreedAt != 0 && map ~= AgreedMap && !Mgr.WallPassed(AgreedAt, AGREED_FOR);
}

// Host: the map change the guest asked for. True: done.
function bool DoTravel()
{
    local int why, owed;

    if (DueAt[K_TRAVEL] == 0 || Mgr.JustPaused())
        return false;
    // never out of our cutscene
    if (Mgr.InCutscene())
    {
        if (Mgr.WallPassed(DueAt[K_TRAVEL], CUT_WAIT_MAX))
            Refuse(K_TRAVEL);
        return false;
    }
    if (Agreed(DueMap[K_TRAVEL]) && !Cut.Owes())
    {
        AgreedAt = 0;
        DueAt[K_TRAVEL] = 0;
        Mgr.LogMsg("session: to "$DueMap[K_TRAVEL]$", we voted for it");
        Cut.Settled();
        Mgr.ShowMsg(Mgr.MsgFollowing, Mgr.RemoteName, DueMap[K_TRAVEL]);
        Mgr.Player.LoadLevel(DueMap[K_TRAVEL]$".unr");
        return true;
    }
    why = HasExit(DueMap[K_TRAVEL], true);
    if (Agreed(DueMap[K_TRAVEL]))
        why = 2;
    if (why != 2 && !OnWord(TravelWords, TravelSpanAt))
    {
        if (Mgr.MayPeerSay())
            Mgr.ShowMsg(GuestWantsText, Mgr.RemoteName, DueMap[K_TRAVEL]);
        Refuse(K_TRAVEL);
        return false;
    }
    // their cutscene, refused before, first: it changes the story here too
    // (free if we stand at the very exit it has; one that leads elsewhere is
    // no reason to stay)
    if (why == 2)
        owed = Cut.OwesExitTo(DueMap[K_TRAVEL]);
    else
        owed = -1;
    if (why == 2 && owed < 0 && WordsSpent())
        Cut.ForgetOwed();
    if (Cut.Owes())
    {
        Cut.PlayOwed(Max(owed, 0), owed >= 0);
        if (DueAt[K_TRAVEL] != 0 && Mgr.WallPassed(DueAt[K_TRAVEL], CUT_WAIT_MAX))
            Refuse(K_TRAVEL);
        return false;
    }
    // one that leads out plays: it goes on to its end first
    if (!Mgr.WallPassed(DueAt[K_TRAVEL], EXIT_CUT_WAIT) && Cut.ExitCutPlays())
        return false;
    if (!Mgr.WallPassed(TraveledAt, Spacing(TRAVEL_EVERY, TravelSpanAt, TravelsInSpan)))
        return false;
    // an exit fired by a clock or a script of the guest's game alone: later,
    // so nobody is thrown through the story level by level
    if (why == 0
        && (!Mgr.WallPassed(DueAt[K_TRAVEL], NO_PROOF_WAIT) || Mgr.Level.TimeSeconds < NO_PROOF_AGE))
        return false;
    CountTravel(why != 2);
    Cut.Settled();
    Mgr.ShowMsg(Mgr.MsgFollowing, Mgr.RemoteName, DueMap[K_TRAVEL]);
    Mgr.Player.LoadLevel(DueMap[K_TRAVEL]$".unr");
    return true;
}

function Refuse(int kind)
{
    DueAt[kind] = 0;
    if (Mgr.MayPeerSay())
        Mgr.LogMsg("session: refused, kind "$kind);
    Mgr.SendPeer("HQNO|"$kind);
}

// Guest: the host's load, at once and without asking again.
function LoadNow()
{
    bLoadSent = true;
    if ((!bHasSave || bUnsure || DueSave != OwnSave) && MayStartAnew())
    {
        StartAnew();
        return;
    }
    // another one than the host's: its progress and our place come from it
    if (bUnsure || DueSave != OwnSave)
        CoopExtMain(Mgr.Ext).Rejoin.FetchAll();
    // unconscious: 30 % health after it, as for the host
    if (Mgr.bDowned)
    {
        Mgr.Player.bCoopDeath = true;
        Mgr.Player.bHarryKilled = true;
    }
    bWorldLoad = true;
    Keep();
    Mgr.LogMsg("session: loading the last save with the host (world "$WorldNo$")");
    // (should our game not survive it, the launcher brings us back)
    Mgr.SendLauncher("LOADING");
    Mgr.bReleased = true;
    Mgr.Player.ConsoleCommand("LoadGame 0");
    Mgr.bReleased = false;
}

// The engine dropped it (it still loaded something else): once more.
function LevelStayed()
{
    if (Mgr.bIsHost)
    {
        if (bWorldLoad && AdvancedAt != 0 && LoadAt == 0)
        {
            AdvancedAt = 0;
            LoadAt = Max(1, Mgr.WallSeconds());
        }
    }
    else if (bLoadSent)
    {
        bLoadSent = false;
        AnewAt = 0;
        DueAt[K_LOAD] = Max(1, Mgr.WallSeconds());
    }
}

// (else our own last save, if there is one: a host cannot start us anew
// again and again)
function bool MayStartAnew()
{
    if (AnewAt == 0)
        return true;
    if (bHasSave)
        return Mgr.WallPassed(AnewAt, ANEW_EVERY);
    return Mgr.WallPassed(AnewAt, ANEW_NO_SAVE);
}

// Guest: the host is at a save we do not have. The map from its start, with
// the host's progress; the host tells us its place.
function StartAnew()
{
    local string map;

    map = Mgr.MapName();
    AnewAt = Mgr.WallSeconds();
    Keep();
    Mgr.LogMsg("session: not our save (host "$DueSave$", ours "$OwnSave$"), starting "$map$" anew beside the host");
    CoopExtMain(Mgr.Ext).Rejoin.FetchAll();
    MapAnew(DueMap[K_LOAD]);
}

// Guest: into the host's world as it is now, whatever ours was.
function JoinWorld(string why)
{
    Mgr.LogMsg("session: "$why$", starting anew beside it");
    AnewAt = Mgr.WallSeconds();
    WorldNo = 0;             // (the host tells its number: nothing to catch up with)
    DueAt[K_LOAD] = 0;
    Keep();
    CoopExtMain(Mgr.Ext).Rejoin.FetchAll();
    MapAnew(Mgr.RemoteMap);
}

// map: the host's ("": ours).
function MapAnew(string map)
{
    if (Mgr.MyHudHealth(false) <= 0)
        Mgr.Player.AddHealth(HEALTH_ANEW);
    Mgr.StartMapAnew(map);
}

// ---------------------------------------------------------------------------
// Messages
// ---------------------------------------------------------------------------

function bool PeerMessage(out string parts[24], int n)
{
    if (Left(parts[2], 2) != "HQ")
        return false;
    if (Mgr.Player == None)
        return true;
    if (Mgr.bIsHost)
    {
        if (parts[2] == "HQASK" && n >= 5)
            Asked(int(parts[3]), parts[4]);
        else if (parts[2] == "HQHAVE" && n >= 4 && parts[3] == string(SaveNo))
            GuestSave = SaveNo;
        return true;
    }
    if (parts[2] == "HQGO" && n >= 6)
        Go(int(parts[3]), Clamp(int(parts[4]), 0, 0xFFFFFFF), parts[5], Clamp(int(parts[6]), 0, 0xFFFFFFF), StoryOf(parts[7], n > 7));
    else if (parts[2] == "HQNO" && n >= 4)
        No(int(parts[3]));
    else if (parts[2] == "HQWORLD" && n >= 9)
    {
        World(Clamp(int(parts[3]), 0, 0xFFFFFFF), parts[4] == "1", int(parts[5]), int(parts[6]), Clamp(int(parts[7]), 0, 0xFFFFFFF),
            parts[9], StoryOf(parts[10], n > 10));
        bWorldTold = true;
        bOtherWorld = Clamp(int(parts[3]), 0, 0xFFFFFFF) != WorldNo;
        CompareStory(parts[9], StoryOf(parts[10], n > 10), parts[11] == "1");
        if (DueAt[K_LOAD] == 0 && Mgr.RemoteMap == Mgr.MapName())
            CompareSaves(Clamp(int(parts[7]), 0, 0xFFFFFFF), parts[8] == "1");
    }
    return true;
}

// Host: the guest asks. Checked against our own game, never taken as said.
function Asked(int kind, string map)
{
    local bool ok;

    if (!class'CoopManager'.static.SafeMapName(map))
        return;
    if (kind == K_PAUSE)
    {
        ok = Mgr.RemoteMap == Mgr.MapName() && HostPause(map == "1", true);
        if (!ok)
            Mgr.SendPeer("HQNO|"$K_PAUSE);
        return;
    }
    // they are not where we are: they follow us first
    if (Mgr.RemoteMap != Mgr.MapName())
    {
        Mgr.LastAnnouncedMap = "";
        ok = false;
    }
    else if (kind == K_LOAD)
        ok = true;    // (looked at in DoLoad)
    else if (kind == K_SAVE)
    {
        if (SavedAt != 0 && !Mgr.WallPassed(SavedAt, SAVE_JUST_DONE))
            TellSave();
        // (not in the middle of a fight, for which there is no book)
        else if (Save.GuestAtBook())
            Save.PeerSave();
        // (the look at all actors: not for every repeat; they ask again)
        else if (Mgr.Level.TimeSeconds >= SaveLookAt || SaveLookAt - Mgr.Level.TimeSeconds > 1)
        {
            SaveLookAt = Mgr.Level.TimeSeconds + 0.3;
            if (Calm(true))
                Save.PeerSave();
        }
        return;
    }
    else if (kind == K_TRAVEL)
    {
        // (the look at all actors: not for every repeat; they ask again)
        if (DueAt[kind] != 0 || (Mgr.Level.TimeSeconds < ExitLookAt && ExitLookAt - Mgr.Level.TimeSeconds < 1))
            return;
        ExitLookAt = Mgr.Level.TimeSeconds + 0.3;
        ok = Mgr.KnownMap(map) && (Agreed(map) || HasExit(map, false) != 0);
    }
    else
        return;
    if (!ok)
    {
        Refuse(kind);
        return;
    }
    // (asked again while it waits: the first one counts)
    if (DueAt[kind] != 0)
        return;
    DueAt[kind] = Max(1, Mgr.WallSeconds());
    DueMap[kind] = map;
}

// The guest's death or cutscene may load the save for both: only where the
// game itself has such a place (a death in a boss fight, beside Goyle, a
// cutscene that loads), or when we are unconscious too. Never out of a duel
// or match we play.
// 0: no, 1: only the guest's game says so, 2: ours shows it, too.
function int MayLoad()
{
    local Actor a;
    local CutScene c;
    local bool bDead;
    local int why;

    if (Mgr.bDowned || Mgr.Player.IsInState('stateDead'))
        return 2;
    if (Match.Playing())
        return 0;
    bDead = Mgr.RHealth <= 0 || Mgr.bRemoteDowned;
    if (bDead && Mgr.Player.Director != None)
        why = 1;
    foreach Mgr.AllActors(class'Actor', a)
    {
        if ((bDead && a.IsA('baseBoss')) || (a.IsA('SleepingGoyle') && PeerAt(a)))
            why = 1;
        c = CutScene(a);
        if (c != None && Cut.LoadsSave(c))
        {
            if (c.bPlaying)
                return 2;
            if (Match.WatchingFlight())
                why = 1;
        }
    }
    return why;
}

// Host: what the guest's figure touches or stands near counts. Not while it
// jumps about the map more than any game makes it.
function bool PlaceCounts()
{
    return !Mgr.bIsHost || Mgr.Level.TimeSeconds - DoubtAt >= NO_PROOF_WAIT;
}

// The guest's figure is at that place, and walked there.
function bool PeerAt(Actor a)
{
    return bPeerSeen && Mgr.Level.TimeSeconds - PeerJumpAt >= NO_PROOF_WAIT
        && VSize(a.Location - Mgr.RLoc) < a.CollisionRadius + EXIT_REACH;
}

// (asked as a message arrives: their newest place counts)
function bool PeerSettled()
{
    WatchPeer();
    return bPeerSeen && Mgr.Level.TimeSeconds - PeerJumpAt >= NO_PROOF_WAIT;
}

// The guest is seen to use this exit: it stands there or at what fires it, or
// a cutscene that fires it plays here, too (2: our own game shows it, or it
// is counted already, see MayGoOnWord).
function int ExitUsed(TriggerChangeLevel t)
{
    local Actor a;
    local CutScene c;
    local int why;

    if (t.bCollideActors && PeerAt(t))
    {
        if (Mgr.Player != None && Cut.StandAt(t))
            return 2;   // we walked there too
        why = 1;
    }
    if (t.Tag == '')
        return why;
    foreach Mgr.AllActors(class'Actor', a)
    {
        if (a.Event == t.Tag && PeerAt(a))
            why = 1;
        c = CutScene(a);
        if (c != None && c.bPlaying && Cut.FiresThis(c, t.Tag))
            return 2;
    }
    return why;
}

function bool FiresExitTo(CutScene c, string map)
{
    local TriggerChangeLevel t;

    if (c == None)
        return false;
    foreach Mgr.AllActors(class'TriggerChangeLevel', t)
        if (t.Tag != '' && (t.NewMapName ~= map || t.NewMapName ~= (map$".unr")) && Cut.FiresThis(c, t.Tag))
            return true;
    return false;
}

// Our map has an exit to that map, or the desk for that duel or match;
// bUsed: and the guest is seen to use it. 0: no, 1: yes, 2: see ExitUsed.
function int HasExit(string map, bool bUsed)
{
    local Actor a;
    local string s;
    local bool bDuel, bQuid;
    local int why, w;

    map = Caps(map);
    bDuel = Left(map, 4) == "DUEL";
    bQuid = map == "QUIDDITCH";
    foreach Mgr.AllActors(class'Actor', a)
    {
        if (TriggerChangeLevel(a) != None)
        {
            s = Caps(TriggerChangeLevel(a).NewMapName);
            if (s == map || s == (map$".UNR"))
            {
                w = 1;
                if (bUsed)
                    w = ExitUsed(TriggerChangeLevel(a));
                why = Max(why, w);
            }
        }
        // (his exit has no place of its own: the guest has his hair)
        else if (SleepingGoyle(a) != None)
        {
            s = Caps(SleepingGoyle(a).NextLevelName);
            if ((s == map || s == (map$".UNR")) && (!bUsed || PeerAt(a)))
                why = Max(why, 1);
        }
        else if (((bQuid && a.IsA('QuidditchKiosk')) || (bDuel && Characters(a) != None && Characters(a).IsDuelVendor()))
            && (!bUsed || PeerAt(a)))
            why = Max(why, 1);
    }
    return why;
}

// more: the number of the save to load; a save: 1 = our game makes it, too
function Go(int kind, int no, string map, int more, int gs)
{
    local bool bNew;

    if (!class'CoopManager'.static.SafeMapName(map))
        return;
    if (kind == K_LOAD)
    {
        WishAt[K_LOAD] = 0;
        if (no == WorldNo)
            return;
        Adopt(no);
        DueSave = more;
        DueMap[K_LOAD] = map;
        // we come from that save this moment
        if (!Mgr.bRejoinPlace)
        {
            DueAt[K_LOAD] = Max(1, Mgr.WallSeconds());
            EndPause();
        }
    }
    else if (kind == K_TRAVEL)
    {
        bNew = no != WorldNo;
        if (bNew && Caps(map) == Mgr.MapName())
        {
            // (refused: HQWORLD brings us there later)
            if (!(WishAt[K_TRAVEL] != 0 && WishMap[K_TRAVEL] ~= map) && !MayAgain())
                return;
            // (a story far off: only as CompareStory does it)
            if (gs > 0 && Abs(gs - 1 - Story()) > STORY_STEP)
                gs = 0;
        }
        if (Mgr.KnownMap(map))
        {
            Adopt(no);
            bWorldLoad = false;
        }
        // (we go there by our own wish without asking MayFollow)
        if (WishAt[K_TRAVEL] != 0 && WishMap[K_TRAVEL] ~= map && bUnkept)
            Keep();
        Mgr.FollowPeerMap(map, WishAt[K_TRAVEL] != 0 && WishMap[K_TRAVEL] ~= map, bNew, gs);
        WishAt[K_TRAVEL] = 0;
    }
    else if (kind == K_SAVE)
    {
        WishAt[K_SAVE] = 0;
        if (map ~= Mgr.MapName())
            TakeSaveNo(no, more == 1);
    }
    else if (kind == K_PAUSE)
    {
        WishAt[K_PAUSE] = 0;
        // (counted here, too: a host cannot hold us)
        if (map == "0")
            EndPause();
        else if (map == "1" && !Paused())
        {
            if ((bMenuAsked || MayPause()) && CountPause(true, 2 * PAUSE_COUNT))
                StartPause();
            else   // (never one game alone)
                Mgr.SendPeer("HQASK|"$K_PAUSE$"|0");
        }
    }
}

// Guest: the host's map has started again. Not again and again.
function bool MayAgain()
{
    if (AgainAt == 0 || Mgr.WallPassed(AgainAt, ANEW_EVERY))
    {
        AgainAt = Mgr.WallSeconds();
        AgainNo = 0;
    }
    AgainNo++;
    bUnkept = true;
    if (AgainNo <= AGAIN_MANY)
        return true;
    if (AnewAt == 0 || Mgr.WallPassed(AnewAt, ANEW_EVERY))
        AnewAt = Mgr.WallSeconds();
    return false;
}

function Adopt(int no)
{
    if (no == WorldNo)
        return;
    WorldNo = no;
    bUnkept = true;
}

function No(int kind)
{
    if (kind <= 0 || kind >= KINDS || WishAt[kind] == 0)
        return;
    WishAt[kind] = 0;
    Refused(kind);
}

// Where the host is. Another number: we missed something.
function World(int no, bool bLoad, int diff, int gameDiff, int save, string map, int gs)
{
    Rules(diff, gameDiff);
    if (no == WorldNo || DueAt[K_LOAD] != 0)
        return;
    // our game was started again: from here on
    if (WorldNo != 0 && bLoad && !Mgr.bRejoinPlace)
    {
        Mgr.LogMsg("session: missed the host's load, catching up");
        WishAt[K_LOAD] = 0;
        DueSave = save;
        DueMap[K_LOAD] = Mgr.RemoteMap;
        DueAt[K_LOAD] = Max(1, Mgr.WallSeconds());
        EndPause();
    }
    else if (WorldNo != 0 && !bLoad && Caps(map) == Mgr.MapName())
    {
        // (not again and again; the host's number comes again)
        if (AnewAt != 0 && !Mgr.WallPassed(AnewAt, ANEW_EVERY))
            return;
        AnewAt = Mgr.WallSeconds();
        Keep();
        Mgr.LogMsg("session: missed that the host's map started again");
        Mgr.FollowPeerMap(map, , true, gs);
    }
    Adopt(no);   // (another map: the host's MAP message brings us there)
}

function int Story()
{
    return CoopExtMain(Mgr.Ext).Progress.StateNumber();
}

function string StorySaid()
{
    return CoopExtMain(Mgr.Ext).Progress.StorySaid();
}

// As CoopManager.FollowState has it.
static function int StoryOf(string s, bool bGiven)
{
    if (!bGiven || s != string(int(s)))
        return 0;
    return Clamp(int(s), 0, 180) + 1;
}

// Guest: the story goes on in both games by the same cutscenes. One we
// missed: the host's state counts.
function CompareStory(string map, int gs, bool bHostInScene)
{
    local bool bAnew;

    if (gs > 0 && Mgr.PendingFollowMap ~= map && Mgr.FollowState == 0)
        Mgr.FollowState = gs;
    if (gs == 0 || gs - 1 == Story() || Caps(map) != Mgr.MapName() || Mgr.PendingFollowMap != "" || DueAt[K_LOAD] != 0)
    {
        StoryOff = 0;
        return;
    }
    if (bHostInScene || Mgr.InCutscene())
        return;
    StoryOff++;
    if (StoryOff < STORY_LOOKS)
        return;
    bAnew = Mgr.Level.TimeSeconds < STORY_ANEW || Abs(gs - 1 - Story()) > STORY_STEP;
    // (a host cannot throw us about in the story, nor start us again and again)
    if ((bAnew && AnewAt != 0 && !Mgr.WallPassed(AnewAt, ANEW_EVERY))
        || (StoryAt != 0 && !Mgr.WallPassed(StoryAt, STORY_EVERY)))
        return;
    StoryOff = 0;
    StoryAt = Max(1, Mgr.WallSeconds());
    Mgr.LogMsg("session: the host's story is at "$(gs - 1)$", ours was at "$Story());
    if (bAnew)
    {
        AnewAt = Mgr.WallSeconds();
        Keep();
        Mgr.FollowPeerMap(map, , true, gs);
    }
    else
        Mgr.Player.SetGameState("GState"$Right("00"$(gs - 1), 3));
}

// The host's difficulty counts for both.
function Rules(int diff, int gameDiff)
{
    switch (diff)
    {
        case 0: Mgr.Player.Difficulty = DifficultyEasy; break;
        case 1: Mgr.Player.Difficulty = DifficultyMedium; break;
        case 2: Mgr.Player.Difficulty = DifficultyHard; break;
    }
    Mgr.Level.Game.Difficulty = Clamp(gameDiff, 0, 3);
}

// ---------------------------------------------------------------------------
// Common pause. Who opens the menu (Esc, map, folio ...) stops both games, and
// the menu opens for both; who closes theirs lets both go on. The host decides.
// The same in a scene: it stops and goes on in both.
// ---------------------------------------------------------------------------

function bool Paused()
{
    return PauseUntil != 0;
}

function int PauseLeft()
{
    return Clamp(PauseUntil - Mgr.WallSeconds(), 0, PAUSE_MAX);
}

function FEBook Book()
{
    if (Mgr.Player == None || Mgr.Player.Player == None || HPConsole(Mgr.Player.Player.Console) == None)
        return None;
    return HPConsole(Mgr.Player.Player.Console).menuBook;
}

function bool MenuOpen()
{
    return Book() != None && Book().bIsOpen;
}

// Every frame, also while the game stands still.
function MenuTick()
{
    local bool bOpen;
    local CoopExtMatch m;

    bOpen = MenuOpen();
    CoopExtMain(Mgr.Ext).Board.Watch();
    if ((bMenuWas && !bOpen) || (bSceneWas && !Mgr.InCutscene()))
        LetGoOfKeys();
    bSceneWas = Mgr.InCutscene();
    m = CoopExtMain(Mgr.Ext).Match;
    // (choosing who plays has its own menu and stands still by itself)
    if (!Mgr.bConnected || Mgr.RemoteMap != Mgr.MapName() || m.Choosing())
        bMenuAsked = false;
    else if (Paused() && !bOpen && !bMenuWas && !bMenuGiven)
    {
        if (CoopExtMain(Mgr.Ext).Board.bTheirs)
            m.OpenMenu("QUID");
        else
            m.OpenMenu();
        bOpen = MenuOpen();
        bMenuGiven = bOpen;
    }
    else if (bOpen && !bMenuWas && !Paused())
    {
        bMenuAsked = true;
        MenuPause(true);
    }
    // (too soon after the last one, or back from the options:
    // again while it is open)
    else if (bOpen && !Paused() && WishAt[K_PAUSE] == 0 && Mgr.WallPassed(PauseAskedAt, PAUSE_REST)
        && (bMenuAsked || (CoopExtMain(Mgr.Ext).Pages.SharedPage() && Book().Root.ModalWindow == None)))
    {
        bMenuAsked = true;
        MenuPause(true);
    }
    else if (!bOpen && bMenuWas && (Paused() || bMenuAsked))
    {
        bMenuAsked = false;
        MenuPause(false);
    }
    bMenuWas = bOpen;
    CoopExtMain(Mgr.Ext).Pages.Watch(bMenuGiven);
    LooseCheck(bOpen);
}

// The common pause without its menu or with our game running: said in the log,
// once each time.
function LooseCheck(bool bOpen)
{
    if (!Paused() || (bOpen && Mgr.Level.Pauser != ""))
        LooseAt = 0;
    else if (LooseAt == 0)
        LooseAt = Max(1, Mgr.WallSeconds());
    else if (LooseAt > 0 && Mgr.WallPassed(LooseAt, 2))
    {
        LooseAt = -1;
        Mgr.LogMsg("session: paused, but menu "$bOpen$" (given "$bMenuGiven$", their map "$Mgr.RemoteMap$"), standing still "$(Mgr.Level.Pauser != "")$", save waiting "$Mgr.Player.bQueuedToSaveGame$", state "$Mgr.Player.GetStateName());
    }
}

function MenuPause(bool bOn)
{
    PauseAskedAt = Mgr.WallSeconds();
    if (!bOn)
        PauseEndedAt = Max(1, Mgr.WallSeconds());
    if (Mgr.bIsHost)
        HostPause(bOn, false);
    else
    {
        Ask(K_PAUSE, string(int(bOn)));
        // ending needs no yes
        if (!bOn)
            EndPause();
    }
}

// A steering key let go while the menu was open is never reported to the
// game: the car or broom would go on steering that way by itself.
function LetGoOfKeys()
{
    local harry h;

    h = Mgr.Player;
    if (h == None)
        return;
    h.bBroomYawLeft = 0;
    h.bBroomYawRight = 0;
    h.bBroomPitchUp = 0;
    h.bBroomPitchDown = 0;
    h.bBroomBoost = 0;
    h.bBroomBrake = 0;
    h.bBroomAction = 0;
    h.bCarBoost = 0;
}

// The partner may not stop us again the moment we went on.
function bool MayPause()
{
    return PauseEndedAt == 0 || Mgr.WallPassed(PauseEndedAt, PAUSE_REST);
}

// Both go on. The menu closes with the pause, whatever page both were reading;
// options and an open question stay.
function EndPause()
{
    if (Paused() && MenuOpen() && Mgr.bConnected && ((CoopExtMain(Mgr.Ext).Pages.SharedPage() && Book().Root.ModalWindow == None)
        || (bMenuGiven && Book().curPage == Book().QuidPage && FEQuidPage(Book().QuidPage).ConfirmReplay == None)))
    {
        CoopExtMain(Mgr.Ext).Match.CloseMenu();
        LetGoOfKeys();
        bMenuWas = false;
    }
    CoopExtMain(Mgr.Ext).Pages.Shut();
    PauseUntil = 0;
    bMenuGiven = false;
    bMenuAsked = false;
}

function bool HostPause(bool bOn, bool bPeer)
{
    if (!bOn)
    {
        EndPause();
        Mgr.SendPeer("HQGO|"$K_PAUSE$"|0|0");
        return true;
    }
    if (Paused())
    {
        Mgr.SendPeer("HQGO|"$K_PAUSE$"|0|1");
        return true;
    }
    if ((bPeer && !MayPause()) || !CountPause(bPeer, PAUSE_COUNT))
    {
        if (!bPeer || Mgr.MayPeerSay())
            Mgr.LogMsg("session: no common pause (partner "$bPeer$", rested "$MayPause()$")");
        return false;
    }
    StartPause();
    Mgr.SendPeer("HQGO|"$K_PAUSE$"|0|1");
    return true;
}

// One pause more. False: too many already.
function bool CountPause(bool bPeer, int most)
{
    if (Mgr.WallPassed(PauseSpanAt, PAUSE_SPAN))
    {
        PauseSpanAt = Mgr.WallSeconds();
        OwnPauses = 0;
        PeerPauses = 0;
    }
    if ((bPeer && PeerPauses >= most) || (!bPeer && OwnPauses >= most))
        return false;
    if (bPeer)
        PeerPauses++;
    else
        OwnPauses++;
    Keep();
    return true;
}

function StartPause()
{
    PauseUntil = Max(1, Mgr.WallSeconds() + PAUSE_MAX);
    Mgr.LogMsg("session: common pause");
}

// By itself after PAUSE_MAX, or when the partner is gone. (Both games count
// it, so a lost message cannot hold one of them.)
function PauseEnd()
{
    if (PauseUntil == 0)
        return;
    if (Mgr.WallSeconds() >= PauseUntil || PauseUntil - Mgr.WallSeconds() > PAUSE_MAX || !Mgr.bConnected)
        EndPause();
}

function string PauseHint()
{
    return Mgr.StrReplace(PauseHintText, "{n}", string(PauseLeft()));
}
