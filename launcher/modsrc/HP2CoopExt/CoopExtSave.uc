//================================================================================
// CoopExtSave - shared saves: every save is made in both games (save books,
// level start, quick save), so "both unconscious" loads the same save in both; a save
// book taken by one player goes away for the other. Who may load or save
// when: CoopExtSession.
//================================================================================

class CoopExtSave extends Object;

var CoopManager Mgr;
var CoopExtCutscene Cut;
var CoopExtSession Session;
var bool bSavePending;        // make a save as soon as it is safe
var bool bLevelStart;         // ... the one of a level start
var float SaveTokens, SaveTokensAt; // saves the partner may still cause (refilled over time)
var bool bPeerSave;            // the pending save is the partner's
var bool bMerged;              // the level start and the partner's one were the same save
var int BookAt;               // host: wall clock, the guest took a save book; 0: no
var bool bQuick;               // quick save asked for (key or ESC menu): done when the game runs
var int QuickAt;               // ... and waits for a safe moment since (wall clock), 0: no
var int LookedAt;              // the last look whether it is possible (wall clock)
var bool bLikely;
var int QuickRestAt;           // the last one made
var string QuickButtonText, QuickTipText, MsgQuickSaved, MsgQuickBlocked;
const QUICK_WAIT = 10;         // seconds a quick save waits for that moment
const QUICK_REST = 20;         // between two of ours
var float UnsafeAt;            // last moment without firm ground
const BOOK_REACH = 2500.0;    // so near the guest is to a book it has taken (it may have run on)
const BOOK_COUNTS = 30;       // the save that goes with a book comes within this time
const FIRM_FOR = 1.0;          // on firm ground this long: a fall is never saved
const PEER_SAVE_EVERY = 20.0;  // the partner's saves: a few at once, then one in this time (the
const PEER_SAVE_BURST = 3.0;   // others come later: both games should have the same last save)

function Init(CoopManager m, CoopExtCutscene c)
{
    Mgr = m;
    Cut = c;
    QuickButtonText = Mgr.Text("QuickButtonText");
    QuickTipText = Mgr.Text("QuickTipText");
    MsgQuickSaved = Mgr.Text("MsgQuickSaved");
    MsgQuickBlocked = Mgr.Text("MsgQuickBlocked");
    LevelReset();
}

// New level or loaded save: a save of this level, so that "both
// unconscious" never loads an older one (games started from the launcher
// have none yet).
function LevelReset()
{
    bSavePending = true;
    bLevelStart = true;
    bPeerSave = false;
    BookAt = 0;
    bQuick = false;
    QuickAt = 0;
    UnsafeAt = Mgr.Level.TimeSeconds;
    SaveTokens = PEER_SAVE_BURST;
    SaveTokensAt = Mgr.Level.TimeSeconds;
    Mgr.bSaveFromPeer = false;
}

// SAVEBOOK from the partner. True if it was ours.
function bool PeerMessage(out string parts[24], int n)
{
    if (parts[2] != "SAVEBOOK")
        return false;
    // only a save book of this map with exactly that plain name
    if (n >= 5 && parts[3] == Mgr.MapName() && class'CoopManager'.static.SafeMapName(parts[4]))
        TakeSaveBook(parts[4]);
    return true;
}

function OnSaveBookTaken(SavePoint b)
{
    if (b != None)
        Mgr.SendPeer("SAVEBOOK|"$Mgr.MapName()$"|"$string(b.Name));
}

// Host: the guest has just taken a save book (which is gone by now): the save
// it asks for belongs to it.
function bool GuestAtBook()
{
    return BookAt != 0 && !Mgr.WallPassed(BookAt, BOOK_COUNTS);
}

function TakeSaveBook(string bookName)
{
    local SavePoint b;

    foreach Mgr.AllActors(class'SavePoint', b)
        if (string(b.Name) ~= bookName)
        {
            if (Mgr.bIsHost && VSize(b.Location - Mgr.RLoc) > BOOK_REACH)
                return;
            BookAt = Max(1, Mgr.WallSeconds());
            b.TakenByPartner();
            if (Mgr.MayPeerSay())
                Mgr.LogMsg("save book "$bookName$" taken by "$Mgr.RemoteName);
            return;
        }
}

// The save the other game makes too: the guest asked for it (host), or the
// host made one (guest).
function PeerSave()
{
    if (bSavePending && !bLevelStart)
        return;
    bSavePending = true;
    bPeerSave = true;
}

// ---- quick save: a save for both, wherever we stand -------------------------

function QuickRequest()
{
    bQuick = true;
}

// Seconds until the next one of ours.
function int QuickLeft()
{
    if (QuickRestAt == 0 || Mgr.WallPassed(QuickRestAt, QUICK_REST))
        return 0;
    return Max(1, QUICK_REST - (Mgr.WallSeconds() - QuickRestAt));
}

// Not where a save would keep us in trouble: a fight, a match, somebody
// unconscious, a scene, one of us on another map.
function bool QuickPossible()
{
    LookedAt = Mgr.WallSeconds();
    bLikely = !Mgr.InCutscene() && !Session.Match.NoSaveNow() && !CoopExtMain(Mgr.Ext).Shop.Busy() && Session.Calm(true)
        && (!Mgr.bConnected || Mgr.RemoteMap == Mgr.MapName());
    return bLikely;
}

// ... looked at once a second.
function bool QuickLikely()
{
    if (LookedAt != Mgr.WallSeconds())
        QuickPossible();
    return bLikely;
}

function QuickTick()
{
    if (bQuick)
    {
        bQuick = false;
        if (bSavePending || QuickAt != 0)
            return;           // one comes already
        if (QuickLeft() > 0 || !QuickPossible())
        {
            Mgr.ShowMsg(MsgQuickBlocked);
            return;
        }
        QuickAt = Max(1, Mgr.WallSeconds());
        // the guest's: the host makes it, and ours with it
        if (Mgr.bIsHost || !Mgr.bConnected)
            bSavePending = true;
        else
            Session.AskSave();
    }
    if (QuickAt == 0 || !Mgr.WallPassed(QuickAt, QUICK_WAIT))
        return;
    QuickAt = 0;
    Session.DropSaveWish();
    if (!bPeerSave && !bLevelStart)
        bSavePending = false;
    Mgr.ShowMsg(MsgQuickBlocked);
}

function Done()
{
    if (QuickAt != 0)
        QuickRestAt = Max(1, Mgr.WallSeconds());
    QuickAt = 0;
    BookAt = 0;
    bSavePending = false;
    bPeerSave = false;
    bLevelStart = false;
}

// A save asked for (partner's save book, level start) waits until we walk
// normally: not in a cutscene, not unconscious, not waiting or getting up.
function Tick(float dt)
{
    local bool bStart;
    local int health;

    if (Mgr.Player == None)
        return;
    QuickTick();
    if (!bSavePending)
        return;
    if (Mgr.Player.Physics != PHYS_Walking)
        UnsafeAt = Mgr.Level.TimeSeconds;
    if (Mgr.Level.TimeSeconds - UnsafeAt < FIRM_FOR || Mgr.JustPaused() || Mgr.InCutscene() || Mgr.bDowned || Cut.Kept.BarrierCut != None
        || Session.Match.NoSaveNow() || CoopExtMain(Mgr.Ext).Shop.Busy() || Mgr.Level.TimeSeconds < Mgr.JustTraveledUntil || Mgr.MyHudHealth(false) <= 0
        || !Mgr.Player.IsInState('PlayerWalking'))
        return;
    // (a quick save of ours: still a good moment?)
    if (QuickAt != 0 && !bPeerSave && !bLevelStart && !(QuickLikely() && QuickPossible()))
        return;
    // a level start is saved for both; a loaded save is that place already
    // (known only now: while a level starts the URL is still the old one)
    bMerged = bLevelStart && bPeerSave;
    bStart = bLevelStart;
    if (bLevelStart)
    {
        bLevelStart = false;
        if (InStr(Caps(Mgr.Level.GetURLMap()), ".USA") >= 0)
        {
            bSavePending = bPeerSave;   // one the partner made meanwhile
            return;
        }
    }
    if (bPeerSave)
    {
        SaveTokens = FMin(PEER_SAVE_BURST, SaveTokens + (Mgr.Level.TimeSeconds - SaveTokensAt) / PEER_SAVE_EVERY);
        SaveTokensAt = Mgr.Level.TimeSeconds;
        if (SaveTokens < 1)
            return;
        SaveTokens -= 1;
    }
    if (Mgr.bIsHost)
        Session.HostSaved(bStart && !bPeerSave);
    else
        Session.GuestSaved(bPeerSave);
    Done();
    // a save book keeps no one at death's door (as SavePoint.OnSaveGame)
    health = Mgr.Player.GetHealthCount();
    if (!bStart && health < Mgr.Player.iMinHealthAfterDeath)
        Mgr.Player.SetHealth(Mgr.Player.iMinHealthAfterDeath);
    Mgr.bSaveFromPeer = true;
    Mgr.Player.SaveGame();
    Mgr.bSaveFromPeer = false;
    if (Mgr.Player.GetHealthCount() != health)
        Mgr.Player.SetHealth(health);
    Mgr.LogMsg("saved (shared save)");
    // (for both only once the guest's is made, too)
    if (Mgr.bIsHost && Mgr.bConnected)
        Session.bTellSaved = !bStart;
    else if (!bStart)
        Mgr.ShowMsg(MsgQuickSaved);
}
