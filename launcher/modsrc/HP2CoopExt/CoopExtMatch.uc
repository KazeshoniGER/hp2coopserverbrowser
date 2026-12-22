//================================================================================
// CoopExtMatch - duels and Quidditch are made for one player. Once both
// players are at the start of the match, both games stand still and both
// choose in the ESC menu who plays (CoopExtMenu). The host decides:
//   - same choice: that player
//   - different choices: the one with priority (first the host, then it
//     changes after every such decision, so it stays fair)
//   - one answered within 20 s: that answer; none: the one with priority
// The chosen player plays; the other one watches (hint "{name} is in a
// duel"). Our own figure and its wand are hidden; in the player's game the
// watcher's figure is not on the stage either.
// Duel: our world goes on, the opponent only replays what it does in the
// player's game (place, animation, upper body, charging, spells, health);
// the partner's spells fly the way they fly there, and only the player's
// game decides hits and bounces, which it sends; our own duel logic stands
// still. The camera stands where the player's camera stands, the spell
// selector shows the player's choice.
// Quidditch: our match stands still and only shows the player's, live:
// figure, view, the other figures and the display (CoopExtQuidWatch). If
// the player leaves meanwhile, our game loads the last save (our match
// stood still, it cannot go on from there).
// The flying car (Extended Mod): our car flies where the player's car
// flies, the view is the player's view, the display the player's display
// (CoopExtFlyWatch); cutscenes, the crash and the end play in both games.
// Who flies is kept for the level: after a crash both games load the save
// and the same player flies on, without choosing again. If the player
// leaves meanwhile, our game loads the last save, as in Quidditch.
// At the end the player's game sends only the result, and the other game
// ends its own match the same way (rank, house points, story and the
// result cutscene stay the same in both games).
// A partner can never decide for us alone: a result counts only while we
// watch, on the same map, once, with the numbers clamped.
//================================================================================

class CoopExtMatch extends Object;

var CoopManager Mgr;
var CoopKeep Kept;

const ST_NONE = 0;       // no match, or solo
const ST_CHOOSE = 1;     // at the match start, choosing (paused)
const ST_PLAY = 2;       // we play
const ST_WATCH = 3;      // the partner plays (paused)
const ST_DONE = 4;       // this match is over

const KIND_DUEL = 1;
const KIND_QUID = 2;
const KIND_FLY = 3;

const PICK_TIME = 20;    // seconds to choose, once both are there
const SEND_EVERY = 2;    // our state to the partner while choosing
const QUID_SETTLE = 0.5; // the director's end state computes the score first
const POSE_EVERY = 0.1;  // duel: the opponent's pose to the watching partner
const OP_REACH = 1500;   // duel: the opponent stays this near its start
const SPELL_NEAR = 400;  // duel: its spells start this near it

var int Phase;
var int Kind;
var string MatchMap;
var int MyPick;          // 0 none, 1 me, 2 the partner
var bool bPeerOpen;      // the partner is at the start of this match too
var int PeerPick;        // the partner's pick, from the partner's side
var int BothOpenAt;      // wall clock, 0 = not yet
var int SentAt;
var string Result;       // the MRESULT we sent on this level
var string Decided;      // host: "H" or "G" once decided
var float EndSeen;       // Quidditch: game time we saw the end state
var bool bAskedMenu;
var float OverSeen;      // duel: game time we saw it end
var bool bWatchView;     // our view follows the partner's figure
var name WonName, LostName;     // the events that end our duel
var CoopExtQuidWatch QW;       // Quidditch: the live picture, both sides
var CoopExtFlyWatch FW;        // flying car: the live picture, both sides
var float PoseAt;        // we play: last pose sent
// watching a duel: the opponent's pose from the player's game
var bool bPoseSeen;
var vector OpLoc;
var int OpYaw, OpSpell, OpHealth, HSpell;
var int ShownSel;              // the partner's spell marked in our spell selector
var int OwnSel;                // our own choice while we watch, -1: none kept
var name OpAnim, OpChanAnim;
var float OpCharge, HCharge;   // -1 = no glow
var int HGlowSpell, OpGlowSpell;  // the spell the shown glow is for
var bool bOverSet;             // we set bDuelIsOver ourselves
var bool bFrozen;                  // our figure is off the stage, the next three are its own values
var bool bOldCollide, bOldBlockActors, bOldBlockPlayers;
var float SpellTokens, SpellTokensAt;

// Host only: the guest has priority at the next conflict (kept for the
// whole session, also across levels).
var bool bGuestFirst;

// Flying car: who flies, kept for this level across loads (defaults stay
// while the game runs); cleared on another level or without the partner.
var string KeptMap;
var bool bKeptWePlay;

var int QuidMap;               // 0 not known yet, 1 a Quidditch or flying car map (partner unseen), 2 not

var string MatchMeText, MatchPartnerText, MatchChooseText, MatchWaitText, MatchPickedText;
var string MatchWatchDuelText, MatchWatchQuidText, MatchWatchFlyText, MsgMatchYou, MsgQuidLeft;

function Init(CoopManager m)
{
    Mgr = m;
    MatchMeText = Mgr.Text("MatchMeText");
    MatchPartnerText = Mgr.Text("MatchPartnerText");
    MatchChooseText = Mgr.Text("MatchChooseText");
    MatchWaitText = Mgr.Text("MatchWaitText");
    MatchPickedText = Mgr.Text("MatchPickedText");
    MatchWatchDuelText = Mgr.Text("MatchWatchDuelText");
    MatchWatchQuidText = Mgr.Text("MatchWatchQuidText");
    MatchWatchFlyText = Mgr.Text("MatchWatchFlyText");
    MsgMatchYou = Mgr.Text("MsgMatchYou");
    MsgQuidLeft = Mgr.Text("MsgQuidLeft");
}

function LevelReset()
{
    Phase = ST_NONE;
    Kind = 0;
    MatchMap = "";
    Result = "";
    MyPick = 0;
    bPeerOpen = false;
    PeerPick = 0;
    BothOpenAt = 0;
    SentAt = 0;
    Decided = "";
    EndSeen = 0;
    OverSeen = 0;
    bWatchView = false;
    Kept.WatchCam = None;
    QW = None;
    FW = None;
    PoseAt = 0;
    bPoseSeen = false;
    Kept.HChargeFX = None;
    Kept.WatchWand = None;
    ShownSel = 0;
    OwnSel = -1;
    bOverSet = false;
    bAskedMenu = false;
    Kept.DuelOp = None;
    QuidMap = 0;
    if (default.KeptMap != Mgr.MapName())
        default.KeptMap = "";
}

function QuidditchDirector Director()
{
    local QuidditchDirector d;

    foreach Mgr.AllActors(class'QuidditchDirector', d)
        return d;
    return None;
}

function FlyingFordDirector FlyDirector()
{
    local FlyingFordDirector d;

    foreach Mgr.AllActors(class'FlyingFordDirector', d)
        return d;
    return None;
}

// The match of this map has started in our game (after its intro: the
// game turns on the duel mode already while the intro cutscene plays).
function int RunningKind()
{
    local QuidditchDirector d;
    local FlyingFordDirector f;

    if (Mgr.Player == None || Mgr.InCutscene() || Mgr.GetExt().CutsceneHeld())
        return 0;
    if (Mgr.Player.bInDuelingMode && !Mgr.Player.bDuelIsOver && Duellist(Mgr.Player.DuelOpponent) != None)
        return KIND_DUEL;
    d = Director();
    if (d != None && d.IsInState('GamePlay'))
        return KIND_QUID;
    f = FlyDirector();
    if (f != None && f.IsInState('GamePlay') && Mgr.Player.IsA('FlyingCarHarry'))
        return KIND_FLY;
    return 0;
}

// No teleports and the like: while choosing, and while the partner plays.
function bool Holds()
{
    return Mgr.bConnected && (Phase == ST_CHOOSE || Phase == ST_WATCH);
}

// The game stands still while choosing (a watched match goes on, see
// WatchTick).
function bool Pauses()
{
    return Mgr.bConnected && Phase == ST_CHOOSE;
}

function bool Choosing()
{
    return Mgr.bConnected && Phase == ST_CHOOSE;
}

function bool Watching()
{
    return Mgr.bConnected && Phase == ST_WATCH;
}

function bool WatchingFlight()
{
    return Watching() && Kind == KIND_FLY;
}

// While we play: a death in Quidditch ends the match, it must not load the
// save in the partner's game (CoopExtSave).
function bool Playing()
{
    return Phase == ST_PLAY;
}

function Tick(float dt)
{
    local int k;

    // the partner left and we play on alone: the match is ours again
    if (!Mgr.bConnected)
    {
        // (the kept flight role stays: after a crash both games load the
        // save, the link drops for a moment and the same player flies on)
        if (Phase == ST_WATCH && (Kind == KIND_QUID || Kind == KIND_FLY) && MatchMap == Mgr.MapName())
        {
            // not gone: their game is already on its way to the next level
            // or loads the save, as ours does when this cutscene ends
            if (Mgr.Level.NextURL == "" && !CoopExtMain(Mgr.Ext).Cut.AnyCutscenePlaying())
                QuidPartnerLeft();
            return;
        }
        if (Phase == ST_CHOOSE || Phase == ST_WATCH)
        {
            Mgr.LogMsg("match: partner gone, we play");
            Phase = ST_PLAY;
        }
        if (bWatchView)
            EndWatchView();
        return;
    }
    if (Phase == ST_NONE)
    {
        k = RunningKind();
        if (k != 0)
            Open(k);
        return;
    }
    if (MatchMap != Mgr.MapName())
        return;
    if (Phase == ST_WATCH)
        WatchTick(dt);
    else if (bWatchView)
        EndWatchView();
    if (Phase == ST_CHOOSE)
        ChooseTick();
    else if (Phase == ST_PLAY)
        PlayTick();
}

function Open(int k)
{
    Kind = k;
    MatchMap = Mgr.MapName();
    if (Mgr.Player != None)
        Kept.DuelOp = Duellist(Mgr.Player.DuelOpponent);
    WonName = '';
    LostName = '';
    if (Kept.DuelOp != None)
    {
        WonName = Kept.DuelOp.WonEventName;
        LostName = Kept.DuelOp.LostEventName;
    }
    // the flight goes on after a load: the same player flies
    if (k == KIND_FLY && default.KeptMap == MatchMap)
    {
        Mgr.LogMsg("match: flight on "$MatchMap$" goes on, we play="$default.bKeptWePlay);
        if (Mgr.bIsHost && default.bKeptWePlay)
            Decided = "H";
        else if (Mgr.bIsHost)
            Decided = "G";
        Start(default.bKeptWePlay);
        return;
    }
    Phase = ST_CHOOSE;
    Mgr.LogMsg("match: start of a "$KindName()$" on "$MatchMap$", choosing who plays");
    SendState();
    if (bPeerOpen && BothOpenAt == 0)
        BothOpenAt = Mgr.WallSeconds();
}

function string KindName()
{
    if (Kind == KIND_QUID)
        return "quidditch";
    if (Kind == KIND_FLY)
        return "flight";
    return "duel";
}

function ChooseTick()
{
    if (Mgr.WallSeconds() - SentAt >= SEND_EVERY)
        SendState();
    if (!bAskedMenu)
    {
        bAskedMenu = true;
        OpenMenu();
    }
    if (Mgr.bIsHost && Decided == "" && bPeerOpen)
        TryDecide();
}

function SendState()
{
    SentAt = Mgr.WallSeconds();
    Mgr.SendPeer("MSTATE|"$MatchMap$"|"$MyPick);
}

// Opens the ESC menu with our two buttons, as the game does for its kiosks.
function OpenMenu()
{
    local HPConsole c;

    if (Mgr.Player == None || Mgr.Player.Player == None)
        return;
    c = HPConsole(Mgr.Player.Player.Console);
    if (c == None || c.bLocked || c.menuBook == None || c.menuBook.bIsOpen)
        return;
    c.bQuickKeyEnable = False;
    c.LaunchUWindow(True);
    c.menuBook.OpenBook("INGAME");
}

// From the ESC menu: 1 = me, 2 = the partner.
function Pick(int p)
{
    if (!Choosing() || (p != 1 && p != 2))
        return;
    MyPick = p;
    Mgr.LogMsg("match: we pick "$p);
    SendState();
    if (Mgr.bIsHost)
        TryDecide();
}

// Host: who plays, as "H" or "G".
function TryDecide()
{
    local string mine, theirs, prio;

    if (Decided != "" || !bPeerOpen || BothOpenAt == 0)
        return;
    if (MyPick == 0 || PeerPick == 0)
        if (!Mgr.WallPassed(BothOpenAt, PICK_TIME))
            return;
    mine = PickRole(MyPick, "H", "G");
    theirs = PickRole(PeerPick, "G", "H");
    prio = "H";
    if (bGuestFirst)
        prio = "G";
    if (mine != "" && (mine == theirs || theirs == ""))
        Decided = mine;
    else if (mine == "" && theirs != "")
        Decided = theirs;
    else
    {
        // different choices, or none: the one with priority decides
        if (prio == "H" && mine != "")
            Decided = mine;
        else if (prio == "G" && theirs != "")
            Decided = theirs;
        else
            Decided = prio;
        default.bGuestFirst = !default.bGuestFirst;
        bGuestFirst = default.bGuestFirst;
    }
    Mgr.LogMsg("match: decided, "$Decided$" plays");
    Mgr.SendPeer("MPLAYER|"$MatchMap$"|"$Decided);
    Start(Decided == "H");
}

// A pick (1 = myself, 2 = the other) as a role.
function string PickRole(int p, string own, string other)
{
    if (p == 1)
        return own;
    if (p == 2)
        return other;
    return "";
}

function Start(bool bWePlay)
{
    if (Kind == KIND_FLY)
    {
        default.KeptMap = MatchMap;
        default.bKeptWePlay = bWePlay;
    }
    if (bWePlay)
    {
        Phase = ST_PLAY;
        // the partner's figure stands still meanwhile
        Mgr.HidePuppet();
        Mgr.ShowMsg(MsgMatchYou);
    }
    else
        Phase = ST_WATCH;
    CloseMenu();
}

function CloseMenu()
{
    local HPConsole c;

    if (Mgr.Player == None || Mgr.Player.Player == None)
        return;
    c = HPConsole(Mgr.Player.Player.Console);
    if (c != None && c.menuBook != None && c.menuBook.bIsOpen)
        c.menuBook.CloseBook();
}

// The partner left while we watched their Quidditch match or flight: ours
// stood still and cannot go on from there, the last save starts it again.
function QuidPartnerLeft()
{
    Mgr.LogMsg("match: partner left during their "$KindName()$", loading the last save");
    EndWatchView();
    Phase = ST_DONE;
    Mgr.ShowMsg(MsgQuidLeft, Mgr.RemoteName);
    if (Mgr.Player != None)
        Mgr.Player.ConsoleCommand("LoadGame 0");
}

// Watching Quidditch: our broom figure shows the partner's flight, the
// camera stands where the partner's camera stands.
function WatchQuid(float dt)
{
    local QuidditchDirector d;

    d = Director();
    if (d == None || Mgr.Player == None)
        return;
    // our match ended on its own after all: it shows its own end
    if (!d.IsInState('GamePlay'))
    {
        Mgr.LogMsg("match: our quidditch left play on its own ("$d.GetStateName()$")");
        EndWatchView();
        Phase = ST_DONE;
        return;
    }
    if (Kept.WatchCam == None)
    {
        Kept.WatchCam = Mgr.Spawn(class'CoopExtWatchCam', , , Mgr.Player.Location, Mgr.Player.Rotation);
        if (Kept.WatchCam == None)
            return;
        Kept.WatchCam.FixBlend = 15.0;
        Mgr.LogMsg("match: watching "$Mgr.RemoteName);
    }
    if (QW == None)
    {
        QW = new class'CoopExtQuidWatch';
        QW.Kept = Kept;
        QW.Init(Mgr, MatchMap);
    }
    bWatchView = true;
    Mgr.Player.ViewTarget = Kept.WatchCam;
    QW.WatchTick(dt, Kept.WatchCam);
}

// Watching: the camera follows the partner's figure (it moves also while
// our game is paused, bAlwaysTick). Our own figure is hidden.
// Watching the flight: during a cutscene (both games play it) the
// cutscene's camera shows it.
function WatchFly(float dt)
{
    if (Mgr.Player == None)
        return;
    if (FW == None)
    {
        FW = new class'CoopExtFlyWatch';
        FW.Init(Mgr, MatchMap);
    }
    if (Mgr.InCutscene() || Mgr.GetExt().CutsceneHeld())
    {
        if (Kept.WatchCam != None && Mgr.Player.ViewTarget == Kept.WatchCam)
            Mgr.Player.ViewTarget = Mgr.Player.Cam;
        return;
    }
    if (Kept.WatchCam == None)
    {
        Kept.WatchCam = Mgr.Spawn(class'CoopExtWatchCam', , , Mgr.Player.Location, Mgr.Player.Rotation);
        if (Kept.WatchCam == None)
            return;
        Kept.WatchCam.FixBlend = 15.0;
        Mgr.LogMsg("match: watching "$Mgr.RemoteName$" fly");
    }
    bWatchView = true;
    Mgr.Player.ViewTarget = Kept.WatchCam;
    FW.WatchTick(dt, Kept.WatchCam);
}

function WatchTick(float dt)
{
    if (Kind == KIND_QUID)
    {
        WatchQuid(dt);
        return;
    }
    if (Kind == KIND_FLY)
    {
        WatchFly(dt);
        return;
    }
    Mgr.UpdatePuppet();
    if (Mgr.Puppet == None || Mgr.Player == None)
        return;
    if (Kept.WatchCam == None)
    {
        Kept.WatchCam = Mgr.Spawn(class'CoopExtWatchCam', , , Mgr.Player.Location, Mgr.Player.Rotation);
        if (Kept.WatchCam == None)
            return;
        Mgr.LogMsg("match: watching "$Mgr.RemoteName);
        if (Kind == KIND_DUEL)
            FreezeDuel();
    }
    Kept.WatchCam.Focus = Mgr.Puppet;
    if (Kind == KIND_DUEL)
        Kept.WatchCam.LookTo = Kept.DuelOp;
    bWatchView = true;
    Mgr.Player.ViewTarget = Kept.WatchCam;
    Mgr.Player.bHidden = true;
    if (Kind == KIND_DUEL)
    {
        ReplayOpponent(dt);
        PartnerGlow();
        // our hidden figure's wand stays dark (keys still switch spells)
        if (baseWand(Mgr.Player.Weapon) != None && baseWand(Mgr.Player.Weapon).bGlowingWand)
            baseWand(Mgr.Player.Weapon).StopGlowingWand();
        // our figure's choice, which the game shows in the spell selector
        // every frame: the partner's while we watch
        if (HSpell != 0)
        {
            if (OwnSel < 0)
                OwnSel = Mgr.Player.CurrentDuelSpell;
            Mgr.Player.CurrentDuelSpell = HSpell - 1;
            if (HSpell != ShownSel)
            {
                ShowSelection(HSpell);
                ShownSel = HSpell;
            }
        }
        if ((Kept.WatchWand == None || Kept.WatchWand.bDeleteMe) && Mgr.Puppet != None)
        {
            Kept.WatchWand = Mgr.Spawn(class'baseWand', Mgr.Puppet, , Mgr.Puppet.Location);
            if (Kept.WatchWand != None)
            {
                Kept.WatchWand.GotoState('');
                Kept.WatchWand.SetCollision(false, false, false);
                Kept.WatchWand.bHidden = true;
            }
        }
    }
}

// While we watch a duel, its spells only show the partner's game.
function bool ShowOnlySpell(baseSpell s)
{
    if (!Watching() || Kind != KIND_DUEL || Kept.DuelOp == None)
        return false;
    return s.Owner == Kept.DuelOp || (Mgr.Puppet != None && s.Owner == Mgr.Puppet);
}

function baseWand RemoteSpellWand()
{
    if (Watching() && Kind == KIND_DUEL)
        return Kept.WatchWand;
    return None;
}

// Our spell got its direction (towards the spell cursor): the watching
// partner's copy flies the same way.
function SpellAimed(baseSpell s)
{
    local int i;

    if (Phase != ST_PLAY || Kind != KIND_DUEL || Kept.DuelOp == None || !Mgr.bConnected || s.Owner != Mgr.Player)
        return;
    i = SpellIdx(s.Class);
    if (i == 0)
        return;
    Mgr.SendPeer("MAIM|"$MatchMap$"|"$i$"|"$int(s.Location.X)$"|"$int(s.Location.Y)$"|"$int(s.Location.Z)
        $"|"$s.Rotation.Pitch$"|"$s.Rotation.Yaw);
}

// The partner's spell got its direction: ours turns the same way.
function PeerAim(out string parts[24])
{
    local class<baseSpell> c;
    local baseSpell s;
    local vector v;
    local rotator r;

    if (Kept.DuelOp == None || Mgr.Puppet == None || !TakeToken())
        return;
    c = SpellClass(int(parts[4]));
    v.X = Mgr.PeerFloat(parts[5], 1000000);
    v.Y = Mgr.PeerFloat(parts[6], 1000000);
    v.Z = Mgr.PeerFloat(parts[7], 1000000);
    if (c == None || VSize(v - Kept.DuelOp.StartLocation) > OP_REACH)
        return;
    s = NearestSpell(c, v);
    if (s == None || s.Owner != Mgr.Puppet)
        return;
    r.Pitch = int(Mgr.PeerFloat(parts[8], 65536));
    r.Yaw = int(Mgr.PeerFloat(parts[9], 65536));
    s.SetSpellDirection(vector(r));
    if (VSize(s.Velocity) > 0)
        s.Velocity = s.CurrentDir * s.Speed;
}

// A spell hit someone in our duel: the watching partner sees it.
function SpellHit(baseSpell s, Actor hit, vector loc)
{
    local int i, who;

    if (Phase != ST_PLAY || Kind != KIND_DUEL || Kept.DuelOp == None || !Mgr.bConnected)
        return;
    if (hit == Kept.DuelOp)
        who = 1;
    else if (hit == Mgr.Player)
        who = 2;
    else
        return;
    i = SpellIdx(s.Class);
    if (i == 0)
        return;
    Mgr.SendPeer("MHT|"$MatchMap$"|"$i$"|"$int(loc.X)$"|"$int(loc.Y)$"|"$int(loc.Z)$"|"$who$"|"$s.SpellCharge);
}

// A spell hit someone in the partner's duel (1 = the opponent, 2 = the
// partner): our copy of it ends there with the same hit effects.
function PeerHit(out string parts[24])
{
    local class<baseSpell> c;
    local baseSpell s;
    local vector v;
    local Actor at;
    local int who;

    if (Kept.DuelOp == None || Mgr.Puppet == None || !TakeToken())
        return;
    c = SpellClass(int(parts[4]));
    v.X = Mgr.PeerFloat(parts[5], 1000000);
    v.Y = Mgr.PeerFloat(parts[6], 1000000);
    v.Z = Mgr.PeerFloat(parts[7], 1000000);
    who = int(parts[8]);
    if (c == None || VSize(v - Kept.DuelOp.StartLocation) > OP_REACH)
        return;
    if (who == 1)
        at = Kept.DuelOp;
    else if (who == 2)
        at = Mgr.Puppet;
    else
        return;
    s = NearestSpell(c, v);
    if (s == None)
    {
        s = Mgr.Spawn(c, , , v);
        if (s == None)
            return;
    }
    s.SetCollision(false, false, false);
    s.SetLocation(v);
    s.SpellCharge = FClamp(Mgr.PeerFloat(parts[9], 10), 0, 5);
    if (who == 1)
        s.SpellWand = Kept.WatchWand;
    else
        s.SpellWand = baseWand(Kept.DuelOp.Weapon);
    s.CreateHitEffects(at, v);
    s.Destroy();
}

// Our copy of a spell near v (none further than 400).
function baseSpell NearestSpell(class<baseSpell> c, vector v)
{
    local baseSpell s, best;
    local float d, bestD;

    bestD = 400;
    foreach Mgr.AllActors(class'baseSpell', s)
        if (s.Class == c && !s.bDeleteMe)
        {
            d = VSize(s.Location - v);
            if (d < bestD)
            {
                bestD = d;
                best = s;
            }
        }
    return best;
}

// Our duel stands still: the opponent does nothing on its own, our figure
// takes no hits (bDuelIsOver) and is out of the way.
function FreezeDuel()
{
    local baseWand hw;

    if (Kept.DuelOp == None)
        return;
    Kept.DuelOp.TurnOffSpellCursor();
    Kept.DuelOp.GotoState('');
    if (Kept.DuelOp.DuellistAnimChannel != None)
        Kept.DuelOp.DuellistAnimChannel.GotoState('');
    Kept.DuelOp.Disable('Tick');
    Kept.DuelOp.Velocity = vect(0,0,0);
    Kept.DuelOp.Acceleration = vect(0,0,0);
    if (!Mgr.Player.bDuelIsOver)
    {
        Mgr.Player.bDuelIsOver = true;
        bOverSet = true;
    }
    // our own figure is not on the stage: neither is its glowing wand
    hw = baseWand(Mgr.Player.Weapon);
    if (hw != None)
    {
        hw.StopGlowingWand();
        hw.bHidden = true;
    }
    if (!bFrozen)
    {
        bOldCollide = Mgr.Player.bCollideActors;
        bOldBlockActors = Mgr.Player.bBlockActors;
        bOldBlockPlayers = Mgr.Player.bBlockPlayers;
    }
    bFrozen = true;
    Mgr.Player.SetCollision(false, false, false);
}

function UnfreezeDuel()
{
    local baseWand w, hw;

    if (Mgr.Player == None)
        return;
    if (bOverSet)
        Mgr.Player.bDuelIsOver = false;
    bOverSet = false;
    if (bFrozen)
        Mgr.Player.SetCollision(bOldCollide, bOldBlockActors, bOldBlockPlayers);
    bFrozen = false;
    if (OwnSel >= 0)
        Mgr.Player.CurrentDuelSpell = OwnSel;
    hw = baseWand(Mgr.Player.Weapon);
    if (hw != None)
    {
        hw.bHidden = false;
        if (Mgr.Player.bInDuelingMode)
            hw.StartGlowingWand(Mgr.Player.DuelSpells[Clamp(Mgr.Player.CurrentDuelSpell, 0, 2)]);
    }
    OwnSel = -1;
    ShowSelection(Mgr.Player.CurrentDuelSpell + 1);
    ShownSel = 0;
    if (Kept.DuelOp == None)
        return;
    w = baseWand(Kept.DuelOp.Weapon);
    if (w != None && w.fxChargeParticles != None && w.fxChargeParticles.bEmit)
        w.StopChargingSpell();
    Kept.DuelOp.Enable('Tick');
    if (Kept.DuelOp.DuellistAnimChannel != None)
    {
        Kept.DuelOp.DuellistAnimType = AT_Replace;
        Kept.DuelOp.DuellistAnimChannel.GotoState('stateIdle');
    }
    // the partner left: the duel is ours now
    if (Phase == ST_PLAY && !Mgr.Player.bDuelIsOver)
    {
        Kept.DuelOp.StartCharging();
        Kept.DuelOp.GotoState('statePatrol');
    }
}

// The opponent as in the player's game.
function ReplayOpponent(float dt)
{
    local baseWand w;
    local rotator r;
    local cAnimChannel ch;

    if (!bPoseSeen || Kept.DuelOp == None)
        return;
    if (VSize(OpLoc - Kept.DuelOp.Location) > 300)
        Kept.DuelOp.SetLocation(OpLoc);
    else
        Kept.DuelOp.SetLocation(Kept.DuelOp.Location + (OpLoc - Kept.DuelOp.Location) * FClamp(dt * 10.0, 0.0, 1.0));
    r = Kept.DuelOp.Rotation;
    r.Yaw = OpYaw;
    Kept.DuelOp.SetRotation(r);
    Kept.DuelOp.Velocity = vect(0,0,0);
    Kept.DuelOp.Acceleration = vect(0,0,0);
    Kept.DuelOp.Health = OpHealth;
    if (OpAnim != '' && Kept.DuelOp.AnimSequence != OpAnim)
        Kept.DuelOp.LoopAnim(OpAnim, 1.0, 0.15);
    // the upper body (casting, charging, hit), as its own channel does it
    // in the player's game - without its logic, which would cast spells
    ch = Kept.DuelOp.DuellistAnimChannel;
    if (ch != None)
    {
        if (OpChanAnim != '' && ch.AnimSequence != OpChanAnim)
        {
            Kept.DuelOp.DuellistAnimType = AT_Combine;
            ch.PlayAnim(OpChanAnim, 1.0, 0.2);
        }
        else if (OpChanAnim == '' && Kept.DuelOp.DuellistAnimType != AT_Replace)
        {
            Kept.DuelOp.DuellistAnimType = AT_Replace;
            Kept.DuelOp.PlayIdle();
        }
    }
    w = baseWand(Kept.DuelOp.Weapon);
    if (w == None)
        return;
    if (OpCharge >= 0)
    {
        if (w.fxChargeParticles == None || !w.fxChargeParticles.bEmit || !w.bSpellCharges || OpGlowSpell != OpSpell)
        {
            w.StartChargingSpell(True, False, SpellClass(OpSpell));
            OpGlowSpell = OpSpell;
        }
        w.fSpellChargeTime = OpCharge * w.fSpellChargeTimeSpan;
    }
    else if (w.bSpellCharges)
        w.StopChargingSpell();
}

// The spell marked in the spell selector on the left (1-3 as SpellClass).
function ShowSelection(int i)
{
    local SpellSelector sel;

    sel = Mgr.Player.HudSpellSelector;
    if (sel == None)
        return;
    if (i == 1)
        sel.SetSelection(SSelection_Rictusempra);
    else if (i == 2)
        sel.SetSelection(SSelection_Mimblewimble);
    else if (i == 3)
        sel.SetSelection(SSelection_Expelliarmus);
}

// The glow on the partner's wand while it charges a spell.
function PartnerGlow()
{
    local baseWand hw;
    local class<ParticleFX> c;
    local vector loc;

    hw = baseWand(Mgr.Player.Weapon);
    if (Kept.HChargeFX != None && HGlowSpell != HSpell)
    {
        Kept.HChargeFX.Destroy();
        Kept.HChargeFX = None;
    }
    if (HCharge < 0 || HSpell == 0 || hw == None || Mgr.Puppet == None || Mgr.Puppet.bHidden)
    {
        if (Kept.HChargeFX != None)
            Kept.HChargeFX.Destroy();
        Kept.HChargeFX = None;
        return;
    }
    if (Mgr.Puppet.Weapon != None)
        loc = Mgr.Puppet.WeaponLoc - (vect(0,0,20) >> Mgr.Puppet.WeaponRot);
    else
        loc = Mgr.Puppet.Location + vector(Mgr.Puppet.Rotation) * 20 + vect(0,0,25);
    if (Kept.HChargeFX == None)
    {
        c = hw.GetChargeParticleClass(SpellClass(HSpell));
        if (c == None)
            return;
        Kept.HChargeFX = Mgr.Spawn(c, , , loc);
        if (Kept.HChargeFX == None)
            return;
        Kept.HChargeFX.EnableEmission(True);
        HGlowSpell = HSpell;
    }
    Kept.HChargeFX.SetLocation(loc);
    hw.ScaleParticles(Kept.HChargeFX, hw.GetChargeParticleFXScale(HCharge));
}

function EndWatchView()
{
    bWatchView = false;
    if (Kind == KIND_DUEL)
        UnfreezeDuel();
    if (QW != None)
        QW.Unfreeze();
    if (FW != None)
        FW.Unfreeze();
    if (Kept.HChargeFX != None)
        Kept.HChargeFX.Destroy();
    Kept.HChargeFX = None;
    if (Kept.WatchWand != None)
        Kept.WatchWand.Destroy();
    Kept.WatchWand = None;
    if (Mgr.Player != None)
    {
        Mgr.Player.bHidden = false;
        if (Kept.WatchCam != None && Mgr.Player.ViewTarget == Kept.WatchCam)
            Mgr.Player.ViewTarget = Mgr.Player.Cam;
    }
    if (Kept.WatchCam != None)
        Kept.WatchCam.Destroy();
    Kept.WatchCam = None;
}

// The duel spells by number (0 = none).
function class<baseSpell> SpellClass(int i)
{
    if (i == 1)
        return class'spellDuelRictusempra';
    if (i == 2)
        return class'spellDuelMimblewimble';
    if (i == 3)
        return class'spellDuelExpelliarmus';
    return None;
}

function int SpellIdx(class<baseSpell> c)
{
    if (c == class'spellDuelRictusempra')
        return 1;
    if (c == class'spellDuelMimblewimble')
        return 2;
    if (c == class'spellDuelExpelliarmus')
        return 3;
    return 0;
}

// -1 = the wand does not glow, else how far it is charged.
function string Charge(baseWand w)
{
    if (w == None || w.fxChargeParticles == None || !w.fxChargeParticles.bEmit)
        return "-1";
    return string(w.fSpellCharge);
}

// We play a duel: the opponent's pose for the watching partner.
function SendPose()
{
    local harry h;
    local string cam;

    h = Mgr.Player;
    PoseAt = Mgr.Level.TimeSeconds;
    // our camera: the watching partner sees the duel from the same spot
    if (h.Cam != None)
        cam = int(h.Cam.Location.X)$"|"$int(h.Cam.Location.Y)$"|"$int(h.Cam.Location.Z)
            $"|"$h.Cam.Rotation.Pitch$"|"$h.Cam.Rotation.Yaw;
    else
        cam = "||||";
    Mgr.SendPeer("MOP|"$MatchMap$"|"$int(Kept.DuelOp.Location.X)$"|"$int(Kept.DuelOp.Location.Y)$"|"$int(Kept.DuelOp.Location.Z)
        $"|"$Kept.DuelOp.Rotation.Yaw$"|"$Kept.DuelOp.AnimSequence
        $"|"$Charge(baseWand(Kept.DuelOp.Weapon))$"|"$SpellIdx(Kept.DuelOp.CurrentSpellClass)$"|"$Kept.DuelOp.Health
        $"|"$Charge(baseWand(h.Weapon))$"|"$SpellIdx(h.DuelSpells[Clamp(h.CurrentDuelSpell, 0, 2)])
        $"|"$ChanAnim(Kept.DuelOp.DuellistAnimChannel)$"|"$cam);
}

// The opponent's upper body animation, "None" while its channel rests.
function string ChanAnim(cAnimChannel ch)
{
    if (ch == None || ch.IsInState('stateIdle') || ch.AnimSequence == '')
        return "None";
    return string(ch.AnimSequence);
}

// A spell bounced off a shield in our duel: the watching partner sees it.
function SpellReflected(baseSpell s, Actor by)
{
    local int i, who;

    if (Phase != ST_PLAY || Kind != KIND_DUEL || Kept.DuelOp == None || !Mgr.bConnected)
        return;
    if (by == Kept.DuelOp)
        who = 1;
    else if (by == Mgr.Player)
        who = 2;
    else
        return;
    i = SpellIdx(s.Class);
    if (i == 0)
        return;
    Mgr.SendPeer("MRF|"$MatchMap$"|"$i$"|"$int(s.Location.X)$"|"$int(s.Location.Y)$"|"$int(s.Location.Z)
        $"|"$who$"|"$s.SpellCharge$"|"$int(s.Speed));
}

// A spell the opponent casts in our duel: the watching partner sees it too.
// While we play a duel or Quidditch, the watching partner's figure is not
// on the stage.
// On a Quidditch map never: each game has its own broom figure there, a
// figure on foot does not belong on the pitch (nor in its cutscenes).
function bool HidePartner()
{
    if (QuidMap == 0)
    {
        QuidMap = 2;
        if (Director() != None || FlyDirector() != None)
            QuidMap = 1;
    }
    return QuidMap == 1 || (Phase == ST_PLAY && Kind != 0);
}

function OtherSpell(baseSpell s, Actor by)
{
    local int i;

    // the partner's spell, which we watch: it flies at the opponent as in
    // the partner's game (it would leave in the direction of the wand)
    if (Watching() && Kind == KIND_DUEL && Kept.DuelOp != None && Mgr.Puppet != None && by == Mgr.Puppet
        && s.TargetActor == Kept.DuelOp && !s.IsA('spellDuelExpelliarmus'))
    {
        s.SetSpellDirection(s.GetTargetHitLocation() - s.Location);
        return;
    }
    if (Phase != ST_PLAY || Kind != KIND_DUEL || Kept.DuelOp == None || by != Kept.DuelOp || !Mgr.bConnected)
        return;
    i = SpellIdx(s.Class);
    if (i == 0)
        return;
    Mgr.SendPeer("MSP|"$MatchMap$"|"$i$"|"$int(s.Location.X)$"|"$int(s.Location.Y)$"|"$int(s.Location.Z)
        $"|"$s.Rotation.Pitch$"|"$s.Rotation.Yaw$"|"$s.SpellCharge);
}

// We play: send the result once the match ended.
function PlayTick()
{
    local QuidditchDirector d;
    local bool bWon;
    local int k;

    if (Kind == KIND_DUEL)
    {
        if (!Mgr.Player.bDuelIsOver)
        {
            if (Kept.DuelOp != None && Mgr.Level.TimeSeconds - PoseAt >= POSE_EVERY)
                SendPose();
            return;
        }
        if (OverSeen == 0)
            OverSeen = Mgr.Level.TimeSeconds;
        // the result cutscene the game started tells won or lost (the
        // health is filled up again by then)
        k = DuelOutcome();
        if (k == 0 && Mgr.Level.TimeSeconds - OverSeen < 3.0)
            return;
        bWon = k != 2;
        Mgr.LogMsg("match: duel over, won="$bWon$" (outcome "$k$")");
        SendResult("MRESULT|"$MatchMap$"|duel|"$B(bWon));
        Phase = ST_DONE;
        return;
    }
    // the flight ends with its cutscene and the level change (both games)
    if (Kind == KIND_FLY)
    {
        if (FW == None)
        {
            FW = new class'CoopExtFlyWatch';
            FW.Init(Mgr, MatchMap);
        }
        if (Mgr.bConnected)
            FW.PlayerTick();
        return;
    }
    d = Director();
    if (d == None)
        return;
    if (!(d.IsInState('GameWon') || d.IsInState('GameLost')))
    {
        // the watching partner sees our match live
        if (Mgr.bConnected)
        {
            if (QW == None)
            {
                QW = new class'CoopExtQuidWatch';
                QW.Kept = Kept;
                QW.Init(Mgr, MatchMap);
            }
            QW.PlayerTick();
        }
        return;
    }
    if (EndSeen == 0)
    {
        EndSeen = Mgr.Level.TimeSeconds;
        return;
    }
    if (Mgr.Level.TimeSeconds - EndSeen < QUID_SETTLE)
        return;
    bWon = d.IsInState('GameWon');
    Mgr.LogMsg("match: quidditch over, won="$bWon$" "$d.GryffScore$":"$d.OpponentScore);
    SendResult("MRESULT|"$MatchMap$"|quid|"$B(bWon)$"|"$d.GryffScore$"|"$d.OpponentScore
        $"|"$B(d.bHarryDied)$"|"$B(d.bInTrench));
    Phase = ST_DONE;
}

function SendResult(string s)
{
    Result = s;
    Mgr.SendPeer(s);
}

// The connection started over: the watching partner needs the result again
// (whoever does not watch any more ignores it).
function LinkReset()
{
    if (Result != "")
        Mgr.SendPeer(Result);
}

// 1 = the win cutscene started, 2 = the loss cutscene, 0 = none yet.
// Also while our cutscene sync still holds it for the partner.
function int DuelOutcome()
{
    local CutScene c;
    local CoopExtCutscene cs;

    cs = CoopExtMain(Mgr.Ext).Cut;
    foreach Mgr.AllActors(class'CutScene', c)
    {
        if (!c.bPlaying && c != cs.Kept.PendingCut && c != cs.Kept.BarrierCut)
            continue;
        if (c.Tag == WonName && WonName != '')
            return 1;
        if (c.Tag == LostName && LostName != '')
            return 2;
    }
    return 0;
}

function bool PeerMessage(out string parts[24], int n)
{
    if (parts[2] == "MSTATE")
    {
        if (n >= 5)
            PeerState(parts[3], int(parts[4]));
        return true;
    }
    if (parts[2] == "MPLAYER")
    {
        // only the host decides, only for the match we choose for
        if (n >= 5 && !Mgr.bIsHost && Phase == ST_CHOOSE && parts[3] == MatchMap
            && (parts[4] == "H" || parts[4] == "G"))
        {
            Mgr.LogMsg("match: "$parts[4]$" plays (host's decision)");
            Start(parts[4] == "G");
        }
        return true;
    }
    if (parts[2] == "MOP")
    {
        if (n >= 20 && Watching() && Kind == KIND_DUEL && parts[3] == MatchMap)
            PeerPose(parts);
        return true;
    }
    if (parts[2] == "MAIM")
    {
        if (n >= 10 && Watching() && Kind == KIND_DUEL && parts[3] == MatchMap)
            PeerAim(parts);
        return true;
    }
    if (parts[2] == "MHT")
    {
        if (n >= 10 && Watching() && Kind == KIND_DUEL && parts[3] == MatchMap)
            PeerHit(parts);
        return true;
    }
    if (parts[2] == "MRF")
    {
        if (n >= 11 && Watching() && Kind == KIND_DUEL && parts[3] == MatchMap)
            PeerReflect(parts);
        return true;
    }
    if (parts[2] == "MSP")
    {
        if (n >= 11 && Watching() && Kind == KIND_DUEL && parts[3] == MatchMap)
            PeerSpell(parts);
        return true;
    }
    if (parts[2] == "MQH" || parts[2] == "MQA" || parts[2] == "MQS")
    {
        if (Watching() && Kind == KIND_QUID && parts[3] == MatchMap && QW != None)
        {
            if (parts[2] == "MQH" && n >= 23)
                QW.PeerHarry(parts, Kept.WatchCam);
            else if (parts[2] == "MQA" && n >= 5)
                QW.PeerAI(parts, n);
            else if (parts[2] == "MQS" && n >= 16)
                QW.PeerHud(parts);
        }
        return true;
    }
    if (parts[2] == "MFH" || parts[2] == "MFS")
    {
        if (Watching() && Kind == KIND_FLY && parts[3] == MatchMap && FW != None)
        {
            if (parts[2] == "MFH" && n >= 22)
                FW.PeerCar(parts, Kept.WatchCam);
            else if (parts[2] == "MFS" && n >= 8)
                FW.PeerHud(parts);
        }
        return true;
    }
    if (parts[2] == "MRESULT")
    {
        if (n >= 6 && Watching() && parts[3] == MatchMap)
            ApplyResult(parts, n);
        return true;
    }
    return false;
}

function PeerState(string map, int p)
{
    if (map != Mgr.MapName() || (MatchMap != "" && map != MatchMap))
        return;
    if (p < 0 || p > 2)
        p = 0;
    // the host chooses again (it does not know who flies any more): we
    // choose again too
    if (!Mgr.bIsHost && Kind == KIND_FLY && map == MatchMap && (Phase == ST_PLAY || Phase == ST_WATCH))
    {
        Mgr.LogMsg("match: the host chooses again who flies");
        if (bWatchView)
            EndWatchView();
        default.KeptMap = "";
        Phase = ST_NONE;
        Kind = 0;
        MatchMap = "";
    }
    bPeerOpen = true;
    PeerPick = p;
    if (Phase == ST_CHOOSE && BothOpenAt == 0)
        BothOpenAt = Mgr.WallSeconds();
    // decided already: the guest missed it
    if (Mgr.bIsHost && Decided != "" && map == MatchMap)
        Mgr.SendPeer("MPLAYER|"$MatchMap$"|"$Decided);
    if (Mgr.bIsHost && Phase == ST_CHOOSE)
        TryDecide();
}

// The opponent's pose in the partner's duel. Only near where it started.
function PeerPose(out string parts[24])
{
    local vector v;

    if (Kept.DuelOp == None)
        return;
    v.X = Mgr.PeerFloat(parts[4], 1000000);
    v.Y = Mgr.PeerFloat(parts[5], 1000000);
    v.Z = Mgr.PeerFloat(parts[6], 1000000);
    if (VSize(v - Kept.DuelOp.StartLocation) > OP_REACH)
        return;
    OpLoc = v;
    OpYaw = int(parts[7]) & 65535;
    OpAnim = Mgr.PeerAnim(parts[8]);
    OpCharge = FClamp(Mgr.PeerFloat(parts[9], 2), -1, 1);
    OpSpell = Clamp(int(parts[10]), 0, 3);
    OpHealth = Clamp(int(parts[11]), 1, Max(1, Kept.DuelOp.nMaxHealth));
    HCharge = FClamp(Mgr.PeerFloat(parts[12], 2), -1, 1);
    HSpell = Clamp(int(parts[13]), 0, 3);
    OpChanAnim = Mgr.PeerAnim(parts[14]);
    bPoseSeen = true;
    // the partner's camera, near the arena only
    if (parts[15] != "" && Kept.WatchCam != None)
    {
        v.X = Mgr.PeerFloat(parts[15], 1000000);
        v.Y = Mgr.PeerFloat(parts[16], 1000000);
        v.Z = Mgr.PeerFloat(parts[17], 1000000);
        if (VSize(v - Kept.DuelOp.StartLocation) <= OP_REACH * 2)
        {
            Kept.WatchCam.FixLoc = v;
            Kept.WatchCam.FixRot.Pitch = int(parts[18]) & 65535;
            Kept.WatchCam.FixRot.Yaw = int(parts[19]) & 65535;
            Kept.WatchCam.FixRot.Roll = 0;
            Kept.WatchCam.bFixed = true;
        }
    }
}

// A spell of the opponent in the partner's duel: shown in ours, flying at
// the partner's figure. Only duel spells, near the opponent, at most 8 a
// second; it cannot hurt us (bDuelIsOver while we watch).
function PeerSpell(out string parts[24])
{
    local class<baseSpell> c;
    local baseSpell s;
    local vector v;
    local rotator r;

    if (Kept.DuelOp == None || Mgr.Puppet == None || !TakeToken())
        return;
    c = SpellClass(int(parts[4]));
    v.X = Mgr.PeerFloat(parts[5], 1000000);
    v.Y = Mgr.PeerFloat(parts[6], 1000000);
    v.Z = Mgr.PeerFloat(parts[7], 1000000);
    if (c == None || VSize(v - Kept.DuelOp.Location) > SPELL_NEAR)
        return;
    r.Pitch = int(parts[8]) & 65535;
    r.Yaw = int(parts[9]) & 65535;
    s = Mgr.Spawn(c, Kept.DuelOp, , v, r);
    if (s == None)
        return;
    s.Instigator = Kept.DuelOp;
    s.InitSpell(Kept.DuelOp, Mgr.Puppet, vect(0,0,0), FClamp(Mgr.PeerFloat(parts[10], 10), 0, 5), baseWand(Kept.DuelOp.Weapon));
}

// At most 8 shown spells a second.
function bool TakeToken()
{
    SpellTokens = FMin(3, SpellTokens + (Mgr.Level.TimeSeconds - SpellTokensAt) * 8);
    SpellTokensAt = Mgr.Level.TimeSeconds;
    if (SpellTokens < 1)
        return false;
    SpellTokens -= 1;
    return true;
}

// A spell bounced off a shield in the partner's duel: our copy of it turns
// around the same way (1 = off the opponent, 2 = off the partner).
function PeerReflect(out string parts[24])
{
    local class<baseSpell> c;
    local baseSpell s, best;
    local vector v;
    local Actor by, at;
    local int who;
    local baseWand w;

    if (Kept.DuelOp == None || Mgr.Puppet == None || !TakeToken())
        return;
    c = SpellClass(int(parts[4]));
    v.X = Mgr.PeerFloat(parts[5], 1000000);
    v.Y = Mgr.PeerFloat(parts[6], 1000000);
    v.Z = Mgr.PeerFloat(parts[7], 1000000);
    who = int(parts[8]);
    if (c == None || VSize(v - Kept.DuelOp.StartLocation) > OP_REACH)
        return;
    if (who == 1)
    {
        by = Kept.DuelOp;
        at = Mgr.Puppet;
    }
    else if (who == 2)
    {
        by = Mgr.Puppet;
        at = Kept.DuelOp;
    }
    else
        return;
    best = NearestSpell(c, v);
    if (best != None)
        best.Destroy();
    if (who == 1 && baseWand(Kept.DuelOp.Weapon) != None)
        baseWand(Kept.DuelOp.Weapon).FlashChargeParticles(class'Exep_Shield');
    else
        Mgr.Spawn(class'Exep_Shield', , , Mgr.Puppet.Location + vector(Mgr.Puppet.Rotation) * 20 + vect(0,0,25));
    s = Mgr.Spawn(c, by, , v, rotator(at.Location - v));
    if (s == None)
        return;
    s.Instigator = Pawn(by);
    if (who == 1)
        w = baseWand(Kept.DuelOp.Weapon);
    else
        w = Kept.WatchWand;
    s.InitSpell(by, at, vect(0,0,0), FClamp(Mgr.PeerFloat(parts[9], 10), 0, 5), w);
    s.Speed = FClamp(Mgr.PeerFloat(parts[10], 100000), 100, 1000);
}

// The partner's match ended: ours ends the same way.
// The catch of the player's game: our broom figure catches the Snitch and
// flies the win path, as the director does on the catch.
function CatchAsPartner(QuidditchDirector d)
{
    local Bludger b;
    local Pawn me;   // as the game does: the name is read through a Pawn

    if (BroomHarry(Mgr.Player) == None || d.Snitch == None)
        return;
    d.bCanReachForSnitch = false;
    BroomHarry(Mgr.Player).SetReaching(false);
    if (d.bInTrench)
        BroomHarry(Mgr.Player).CatchTarget(d.Snitch);
    else
        BroomHarry(Mgr.Player).CatchTarget(d.Snitch, 'IP_HarryWin_Loop');
    if (Mgr.Player.Cam != None)
    {
        me = Mgr.Player;
        Mgr.Player.Cam.SetTargetActor(me.Name);
    }
    if (d.Seeker != None)
    {
        d.Seeker.SetLookForTarget(None);
        d.Seeker.SetKickTargetClass('None');
        if (!d.bInTrench)
        {
            d.Seeker.PathToFly = 'LoserIPSpot';
            d.Seeker.GotoState('GetBackOnPath');
        }
    }
    foreach Mgr.AllActors(class'Bludger', b)
        b.SeekTarget(None);
}

function ApplyResult(out string parts[24], int n)
{
    local Duellist du;
    local QuidditchDirector d;
    local bool bWon;
    local int g, o;

    bWon = parts[5] == "1";
    if (parts[4] == "duel" && Kind == KIND_DUEL)
    {
        du = Kept.DuelOp;
        // our duel moves on again, then ends as in the player's game
        EndWatchView();
        if (du == None || Mgr.Player.bDuelIsOver)
            return;
        Phase = ST_DONE;
        Mgr.LogMsg("match: partner's duel over, won="$bWon);
        if (bWon)
            du.HarryWonDuel();
        else
        {
            Mgr.Player.bDuelIsOver = True;
            Mgr.Player.UpdateDuelingRanks(False);
            du.SentEvent(du.LostEventName);
        }
        return;
    }
    if (parts[4] == "quid" && Kind == KIND_QUID && n >= 10)
    {
        d = Director();
        if (d == None || !d.IsInState('GamePlay'))
            return;
        // our match moves again, then ends as in the player's game
        EndWatchView();
        Phase = ST_DONE;
        g = Clamp(int(parts[6]), 0, 2000);
        o = Clamp(int(parts[7]), 0, 2000);
        Mgr.LogMsg("match: partner's quidditch over, won="$bWon$" "$g$":"$o);
        d.bHarryDied = parts[8] == "1" && !bWon;
        d.bInTrench = parts[9] == "1";
        // the end state adds the 150 of the snitch to the winner again
        if (bWon)
        {
            d.GryffScore = Max(0, g - 150);
            d.OpponentScore = o;
            if (d.ScoreBoard != None)
                d.ScoreBoard.SetOpponentScore(o);
            CatchAsPartner(d);
            d.GotoState('GameWon');
        }
        else
        {
            d.GryffScore = g;
            d.OpponentScore = Max(0, o - 150);
            if (d.ScoreBoard != None)
                d.ScoreBoard.SetGryffindorScore(g);
            d.GotoState('GameLost');
        }
    }
}

function string B(bool b)
{
    if (b)
        return "1";
    return "0";
}

// Seconds left to choose, 0 = not counting yet.
function int ChooseLeft()
{
    if (!Choosing() || BothOpenAt == 0)
        return 0;
    return Max(1, PICK_TIME - (Mgr.WallSeconds() - BothOpenAt));
}

// The hint in the middle of the screen ("" = none).
function string HintText()
{
    if (Watching())
    {
        if (Kind == KIND_QUID)
            return MatchWatchQuidText;
        if (Kind == KIND_FLY)
            return MatchWatchFlyText;
        return MatchWatchDuelText;
    }
    if (!Choosing())
        return "";
    if (!bPeerOpen)
        return MatchWaitText;
    if (MyPick != 0)
        return Mgr.StrReplace(MatchPickedText, "{n}", string(ChooseLeft()));
    return Mgr.StrReplace(MatchChooseText, "{n}", string(ChooseLeft()));
}

defaultproperties
{
    OwnSel=-1
}
