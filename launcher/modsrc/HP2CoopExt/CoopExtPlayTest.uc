//================================================================================
// CoopExtPlayTest - plays a few steps by itself (tests only: the launcher's
// -test-play switches it on, players never have it): a chest opens in both
// games, both collect, the guest defeats what it runs, the host collects the
// drops. The counters of both games are logged after each step and have to
// be the same.
//================================================================================

class CoopExtPlayTest extends Object
    config(HP2Coop);

var config bool bOn;

var CoopManager Mgr;
var CoopKeep Kept;
var CoopExtFoes Foes;
var CoopExtGoodies Goodies;
var CoopExtCheck Check;
var float Clock;
var int Step;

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
    if (!bOn || Mgr.Player == None || !Mgr.PartnerOnMap() || Mgr.InCutscene() || StepAt(Step) < 0)
        return;
    Clock += dt;
    if (Clock >= StepAt(Step))
        Play(Step++);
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
