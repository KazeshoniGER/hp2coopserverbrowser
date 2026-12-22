//================================================================================
// CoopExtPlayTest - plays a few steps by itself (tests only: the launcher's
// -test-play switches it on, players never have it): a chest opens in both
// games, both collect, the guest defeats what it runs, the host collects the
// drops. The counters of both games are logged after each step and have to
// be the same. On two maps it plays something else: bars that shut and the
// last save (Adv1Willow), a crash of the flying car (FlyingFordCutScene).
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
var int Round;                // these go on after a loaded save (the default is kept)
var vector WalkTo;
var bool bWalk;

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
    if (bOn && Mgr.Player != None && (Mgr.MapName() == "ADV1WILLOW" || Mgr.MapName() == "FLYINGFORDCUTSCENE"))
    {
        if (Mgr.PartnerOnMap() && !Mgr.InCutscene() && !Mgr.CutsceneHeld())
            RoundTick(dt);
        return;
    }
    if (!bOn || Mgr.Player == None || !Mgr.PartnerOnMap() || Mgr.InCutscene() || StepAt(Step) < 0)
        return;
    Clock += dt;
    if (Clock >= StepAt(Step))
        Play(Step++);
}

function NextRound()
{
    default.Round++;
    Clock = 0;
}

function PutAt(float x, float y, float z)
{
    local vector v;

    v.X = x;
    v.Y = y;
    v.Z = z;
    Mgr.LogMsg("PLAY round "$default.Round$": put there="$Mgr.Player.SetLocation(v)$" at "$Mgr.Player.Location);
}

function RoundTick(float dt)
{
    local Mover m;
    local vector d;

    Clock += dt;
    if (bWalk)
    {
        d = WalkTo - Mgr.Player.Location;
        d.Z = 0;
        if (VSize(d) < 20)
            bWalk = false;
        else
            Mgr.Player.SetLocation(Mgr.Player.Location + Normal(d) * FMin(VSize(d), 300 * dt));
    }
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
        if (default.Round < 2 && Clock > 12)
        {
            NextRound();
            if (Match.Playing())
            {
                Mgr.LogMsg("PLAY round "$default.Round$": our car crashes");
                Mgr.Player.TriggerEvent('PlaneCrashCS', None, None);
            }
        }
        return;
    }
    switch (default.Round)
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
    }
}

function Play(int n)
{
    local chestbronze c;
    local Bowtruckle b;
    local GNOME g;

    switch (n)
    {
        case 0:
            foreach Mgr.AllActors(class'chestbronze', c)
                break;
            Say("chest "$c$", moved="$MoveNear(c));
            break;
        case 1:
            foreach Mgr.AllActors(class'chestbronze', c)
                break;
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
