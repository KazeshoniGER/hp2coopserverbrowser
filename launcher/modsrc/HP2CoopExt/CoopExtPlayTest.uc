//================================================================================
// CoopExtPlayTest - plays a few steps by itself (tests only: the launcher's
// -test-play switches it on, players never have it): a chest opens in both
// games, both collect, the guest defeats what it runs, the host collects the
// drops. The counters of both games are logged after each step and have to
// be the same. On two maps it plays something else: bars that shut and the
// last save, then the guest's own save, load, pause and exit (Adv1Willow),
// a crash of the flying car (FlyingFordCutScene). Where doors wait
// (CoopExtGates), each of them: the host walks through, it is set off and
// has to stay open; the guest walks through and it has to shut.
//================================================================================

class CoopExtPlayTest extends Object
    config(HP2Coop);

var config bool bOn;

var CoopManager Mgr;
var CoopKeep Kept;
var CoopExtFoes Foes;
var CoopExtGoodies Goodies;
var CoopExtCheck Check;
var CoopExtMatch Match;
var float Clock;
var int Step;
var config int Round;         // these go on after a loaded save
var vector WalkTo;
var bool bWalk;
var int PauseAt;              // wall clock, the pause of the test
var bool bPauseEnded;
var bool bTold;
var int DoorNo, DoorStep;     // the door in turn: number of its mover
var float DoorClock;
var vector DoorAt, DoorDir;

// When step n starts, in seconds with both players here (-1: no more).
static function float StepAt(int n)
{
    switch (n)
    {
        case 0: return 6;
        case 1: return 9;
        case 2: return 14;
        case 3: return 18;
        case 4: return 19;
        case 5: return 24;
        case 6: return 26;
        case 7: return 31;
        case 8: return 31.7;
        case 9: return 32.2;
        case 10: return 36;
    }
    return -1;
}

function Tick(float dt)
{
    // what we have at the start of each level
    if (bOn && !bTold && Mgr.Player != None && Mgr.bConnected && !Mgr.bChapterReload && !CoopExtMain(Mgr.Ext).Progress.Pending())
    {
        bTold = true;
        Mgr.LogMsg("PLAY level "$Mgr.MapName()$": "$Check.Globals());
    }
    if (bOn && Mgr.Player != None && (Mgr.MapName() == "ADV1WILLOW" || Mgr.MapName() == "FLYINGFORDCUTSCENE"))
    {
        if (Mgr.PartnerOnMap() && !Mgr.InCutscene() && !Mgr.CutsceneHeld())
            RoundTick(dt);
        return;
    }
    if (!bOn || Mgr.Player == None || !Mgr.PartnerOnMap() || Mgr.InCutscene())
        return;
    if (StepAt(Step) < 0)
    {
        DoorTick(dt);
        return;
    }
    Clock += dt;
    if (Clock >= StepAt(Step))
        Play(Step++);
}

// The game stands still, only this runs on.
function PausedTick()
{
    local CoopExtSession s;

    s = CoopExtMain(Mgr.Ext).Session;
    if (!bOn || !s.Paused())
        return;
    if (PauseAt == 0)
    {
        PauseAt = Mgr.WallSeconds();
        Mgr.LogMsg("PLAY: paused="$(Mgr.Level.Pauser != "")$", "$s.PauseHint());
    }
    else if (!Mgr.bIsHost && !bPauseEnded && Mgr.WallPassed(PauseAt, 5))
    {
        bPauseEnded = true;
        s.MenuPause(false);
    }
}

function NextRound()
{
    Round++;
    default.Round = Round;
    SaveConfig();
    Clock = 0;
}

function PutAt(float x, float y, float z)
{
    local vector v;

    v.X = x;
    v.Y = y;
    v.Z = z;
    Mgr.LogMsg("PLAY round "$Round$": put there="$Mgr.Player.SetLocation(v)$" at "$Mgr.Player.Location);
}

function Walk(float dt)
{
    local vector d;

    if (!bWalk)
        return;
    d = WalkTo - Mgr.Player.Location;
    d.Z = 0;
    if (VSize(d) < 20)
        bWalk = false;
    else
        Mgr.Player.SetLocation(Mgr.Player.Location + Normal(d) * FMin(VSize(d), 300 * dt));
}

function DoorTick(float dt)
{
    local CoopExtGates g;
    local vector v;
    local int k, best;

    g = CoopExtMain(Mgr.Ext).Gates;
    if (DoorNo >= 10000)
        return;
    DoorClock += dt;
    Walk(dt);
    switch (DoorStep)
    {
        case 0:   // both before it
            if (DoorClock < 2)
                return;
            best = -1;
            for (k = 0; k < ArrayCount(g.WaitGate); k++)
                if (g.WaitGate[k] >= 0 && g.Gate[g.WaitGate[k]] >= DoorNo
                    && (best < 0 || g.WaitGate[k] < g.WaitGate[best]))
                    best = k;
            if (best < 0)
            {
                DoorNo = 10000;
                Mgr.LogMsg("PLAY door: no more");
                return;
            }
            DoorNo = g.Gate[g.WaitGate[best]];
            Kept.TestDoor = Kept.MoverAt(DoorNo);
            DoorAt = g.WaitAt[best];
            DoorDir = g.WaitDir[best];
            if (DoorDir.X + DoorDir.Y < 0)
                DoorDir = -DoorDir;
            v = DoorAt - DoorDir * (100 + 50 * int(Mgr.bIsHost));
            PutAt(v.X, v.Y, v.Z);
            break;
        case 1:   // the host goes through
            if (DoorClock < 2)
                return;
            WalkTo = DoorAt + DoorDir * 140;
            bWalk = Mgr.bIsHost;
            break;
        case 2:
            if (DoorClock < 3)
                return;
            Mgr.Player.TriggerEvent(Kept.TestDoor.Tag, None, None);
            break;
        case 3:   // still open? the guest comes after
            if (DoorClock < 3)
                return;
            Mgr.LogMsg("PLAY door "$Kept.TestDoor.Tag$": one through, key="$Kept.TestDoor.KeyNum$" at "$Mgr.Player.Location);
            WalkTo = DoorAt + DoorDir * 90;
            bWalk = !Mgr.bIsHost;
            break;
        case 4:
            if (DoorClock < 5)
                return;
            Mgr.LogMsg("PLAY door "$Kept.TestDoor.Tag$": both through, key="$Kept.TestDoor.KeyNum$" at "$Mgr.Player.Location);
            DoorNo++;
            break;
    }
    DoorClock = 0;
    DoorStep = (DoorStep + 1) % 5;
}

function RoundTick(float dt)
{
    local Mover m;
    local TriggerChangeLevel t;

    Clock += dt;
    Walk(dt);
    if (Mgr.MapName() == "FLYINGFORDCUTSCENE")
    {
        if (Match.Choosing())
        {
            if (Mgr.bIsHost && Clock > 5)
                Match.Pick(1);
            return;
        }
        if (!Match.Playing() && !Match.Watching())
            return;
        if (Round < 2 && Clock > 12)
        {
            NextRound();
            if (Match.Playing())
            {
                Mgr.LogMsg("PLAY round "$Round$": our car crashes");
                Mgr.Player.TriggerEvent('PlaneCrashCS', None, None);
            }
        }
        return;
    }
    switch (Round)
    {
        case 0:   // the host walks through the bars, the guest stays outside
            if (Clock < 8)
                return;
            NextRound();
            PutAt(-1270 + 44 * int(Mgr.bIsHost), 910 - 44 * int(Mgr.bIsHost), -440);
            break;
        case 1:
            if (Clock < 2)
                return;
            NextRound();
            WalkTo = vect(-961,612,0);
            bWalk = Mgr.bIsHost;
            break;
        case 2:   // the bars wait 30 s for the guest, then he is brought
            if (Clock < 36)
                return;
            NextRound();
            Mgr.LogMsg("PLAY: after the bars at "$Mgr.Player.Location$", inside="$(Mgr.Player.Location.X - Mgr.Player.Location.Y > -1872));
            foreach Mgr.AllActors(class'Mover', m, 'RonGate')
                m.Trigger(Mgr.Player, Mgr.Player);
            break;
        case 3:
            if (Clock < 4)
                return;
            NextRound();
            PutAt(1262 + 40 * int(Mgr.bIsHost), -320, -450);
            break;
        case 4:   // the host goes through, the guest 5 s later
            if (Clock < 2 + 5 * int(!Mgr.bIsHost))
                return;
            NextRound();
            WalkTo = vect(1500,-320,0);
            WalkTo.Y -= 50 * int(Mgr.bIsHost);
            bWalk = true;
            break;
        case 5:
            if (Clock < 4 + 5 * int(Mgr.bIsHost))
                return;
            NextRound();
            foreach Mgr.AllActors(class'Mover', m, 'Block04')
                Mgr.LogMsg("PLAY: after the second bars at "$Mgr.Player.Location$", shut="$m.KeyNum);
            break;
        case 6:   // the last save, both agree
            if (Clock < 2 + 2 * int(!Mgr.bIsHost))
                return;
            NextRound();
            CoopExtMain(Mgr.Ext).LoadVote.MenuRequest();
            break;
        case 7:
            if (Clock < 12)
                return;
            NextRound();
            Mgr.LogMsg("PLAY: after the load map="$Mgr.MapName()$" partner map="$Mgr.RemoteMap$" figure hidden="$(Mgr.Puppet == None || Mgr.Puppet.bHidden));
            break;
        case 8:   // the guest saves: both do
            if (Clock < 8)
                return;
            NextRound();
            Mgr.LogMsg("PLAY: difficulty "$Mgr.Player.Difficulty$", world "$CoopExtMain(Mgr.Ext).Session.WorldNo);
            if (!Mgr.bIsHost)
                Mgr.Player.SaveGame();
            break;
        case 9:   // it loads for no reason: the host says no
            if (Clock < 8)
                return;
            NextRound();
            if (!Mgr.bIsHost)
                Mgr.Player.ConsoleCommand("LoadGame 0");
            break;
        case 10:  // a pause for both, ended by the guest (PausedTick)
            if (Clock < 5)
                return;
            NextRound();
            if (!Mgr.bIsHost)
                CoopExtMain(Mgr.Ext).Match.OpenMenu();
            break;
        case 11:
            if (PauseAt != 0)
                NextRound();
            break;
        case 12:  // the guest takes an exit: both change the map
            if (Clock < 6)
                return;
            NextRound();
            Mgr.LogMsg("PLAY: the pause is over");
            if (Mgr.bIsHost)
                break;
            foreach Mgr.AllActors(class'TriggerChangeLevel', t)
                if (Mgr.KnownMap(Mgr.StrReplace(Caps(t.NewMapName), ".UNR", "")))
                {
                    Mgr.LogMsg("PLAY: exit "$t$" to "$t.NewMapName);
                    t.ProcessTrigger();
                    break;
                }
            break;
    }
}

// (EntryHall_Hub has one without a place, outside of everything)
function chestbronze Chest()
{
    local chestbronze c;

    foreach Mgr.AllActors(class'chestbronze', c)
        if (c.Location != vect(0,0,0))
            return c;
    return None;
}

function Play(int n)
{
    local chestbronze c;
    local Bowtruckle b;
    local GNOME g;

    switch (n)
    {
        case 0:
            c = Chest();
            Say("chest "$c$", moved="$MoveNear(c));
            break;
        case 1:
            c = Chest();
            if (c != None)
                c.HandleSpellAlohomora();
            break;
        case 2:
            Say("chest open, "$Items());
            Collect(Mgr.bIsHost, !Mgr.bIsHost);
            break;
        case 3:
            Say("both collected, "$Items());
            break;
        case 4:
            foreach Mgr.AllActors(class'Bowtruckle', b)
                break;
            if (!Mgr.bIsHost)
                Say("bowtruckle "$b$", moved="$MoveNear(b));
            break;
        case 6:
            foreach Mgr.AllActors(class'GNOME', g)
                break;
            if (!Mgr.bIsHost)
                Say("gnome "$g$", moved="$MoveNear(g));
            break;
        case 5:
        case 7:
            if (!Mgr.bIsHost)
                Defeat();
            break;
        case 8:
            Say("guest's enemies dropped, "$Items());
            break;
        case 9:
            Collect(Mgr.bIsHost, Mgr.bIsHost);
            break;
        case 10:
            Say("host collected, "$Items());
            break;
    }
}

function Say(string s)
{
    Mgr.LogMsg("PLAY "$Step$": "$s$" | "$Check.Globals());
}

function string Items()
{
    local int i, n;

    for (i = 0; i < Goodies.NumItems; i++)
        if (!Goodies.Taken(Kept.Item[i]))
            n++;
    return "items="$n;
}

// Picks up the shared items with an even and/or an odd number.
function Collect(bool bEven, bool bOdd)
{
    local int i, n;
    local bool bIsOdd;

    for (i = 0; i < Goodies.NumItems; i++)
    {
        bIsOdd = (Goodies.ItemId[i] & 1) != 0;
        if (Goodies.Taken(Kept.Item[i]) || Goodies.ItemId[i] < 0 || (bIsOdd && !bOdd) || (!bIsOdd && !bEven))
            continue;
        Kept.Item[i].DoPickupProp();
        n++;
    }
    Say("picked up "$n);
}

function Defeat()
{
    local int i;
    local GNOME g;

    for (i = 0; i < Foes.NumFoes; i++)
    {
        if (Foes.bMine[i] == 0 || !Foes.Alive(i))
            continue;
        g = GNOME(Kept.Foes[i]);
        if (g != None)
        {
            g.HarryDropBeans(3);   // above the player: always room there
            Say("gnome "$g$" robs 3 beans");
        }
        else if (Bowtruckle(Kept.Foes[i]) != None)
        {
            Say("defeats "$Kept.Foes[i]);
            Kept.Foes[i].HandleSpellDiffindo();
        }
    }
}

function bool MoveNear(Actor a)
{
    local int i;
    local vector D;

    if (a == None)
        return false;
    for (i = 0; i < 8; i++)
    {
        D.X = 130;
        D.Z = 40;
        D = D >> (rot(0,8192,0) * (i + 4 * int(Mgr.bIsHost)));
        if (Mgr.Player.FastTrace(a.Location + D, a.Location) && Mgr.Player.SetLocation(a.Location + D))
            return true;
    }
    return false;
}
