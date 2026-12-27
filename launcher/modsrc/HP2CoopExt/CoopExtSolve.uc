//================================================================================
// CoopExtSolve - "Finish the nearest task" in the ESC menu, for the host.
//
// For players who are locked in, because a riddle does not come to its end:
// what is nearest to the host and not done yet is done, as if the players
// had managed it. That is
// - a counter that still waits (two snails on their plates, both crabs in
//   their cages): it is full, and what follows goes on as always;
// - a sequence of steps: its next step;
// - a door that shuts off a way: what opens it on this map happens; should
//   that no longer move it, the door itself is opened.
// Never: whatever leads to another map, a fight, a duel or a lesson.
//
// The guest cannot ask for it, and gets nothing but the result: counters (CT)
// and doors (MV) come as always, SOLVE only shows the message.
//================================================================================

class CoopExtSolve extends Object;

const REACH = 6000.0;         // a task further off is not "near"
const EVERY = 5;              // seconds
const LOOK_AT = 24;           // so many doors are measured at most
const HIDDEN = 2.0;           // out of sight counts as this many times as far
const OPEN_AFTER = 3.0;       // the door has not moved by then: it is opened itself

var CoopManager Mgr;
var CoopKeep Kept;
var CoopExtWorld World;
var CoopExtCounts Counts;
var CoopExtGates Gates;
var string ButtonText;
var bool bRequest;
var int LastAt;               // wall clock
var name DueTag;              // this door should move now
var float DueAt;

function Init(CoopManager m)
{
    Mgr = m;
    ButtonText = Mgr.Text("SolveButtonText")$" - "$Mgr.Text("SolveTipText");
}

function LevelReset()
{
    bRequest = false;
    DueTag = '';
}

function bool MenuShow()
{
    return Mgr.bIsHost && Mgr.bConnected;
}

function bool Greyed()
{
    return bRequest || Mgr.InCutscene() || Mgr.CutsceneHeld() || (LastAt != 0 && !Mgr.WallPassed(LastAt, EVERY));
}

function string Tip()
{
    return ButtonText;
}

// From the ESC menu; done as soon as the game runs.
function MenuRequest()
{
    bRequest = true;
}

function Tick(float dt)
{
    if (Mgr.Player == None)
        return;
    if (DueTag != '' && Mgr.Level.TimeSeconds > DueAt)
        OpenDoor();
    if (!bRequest || Mgr.InCutscene() || Mgr.CutsceneHeld())
        return;
    bRequest = false;
    if (!MenuShow())
        return;
    LastAt = Max(1, Mgr.WallSeconds());
    if (Solve())
    {
        Mgr.ShowMsg(Mgr.Text("MsgSolved"), Mgr.PlayerName);
        Mgr.SendPeer("SOLVE|"$Mgr.MapName());
    }
    else
        Mgr.ShowMsg(Mgr.Text("MsgSolveNone"));
}

// SOLVE from the host. True if it was ours.
function bool PeerMessage(out string parts[24], int n)
{
    if (parts[2] != "SOLVE")
        return false;
    if (!Mgr.bIsHost && n >= 4 && parts[3] == Mgr.MapName() && (LastAt == 0 || Mgr.WallPassed(LastAt, EVERY - 2)))
    {
        LastAt = Max(1, Mgr.WallSeconds());
        Mgr.ShowMsg(Mgr.Text("MsgSolved"), Mgr.RemoteName);
    }
    return true;
}

function bool Solve()
{
    local int i, best, tries, door;
    local float d, bestd, doord;
    local byte bNo[512];

    best = -1;
    for (i = 0; i < Counts.NumCounters; i++)
        if (Counts.Unfinished(i) && Allowed(Counts.NextEvent(i)))
        {
            d = CounterDist(i);
            if (d < REACH && (best < 0 || d < bestd))
            {
                best = i;
                bestd = d;
            }
        }
    // a nearer door that shuts off a way
    door = -1;
    while (tries < LOOK_AT)
    {
        door = -1;
        for (i = 0; i < World.NumMovers; i++)
        {
            if (bNo[i] != 0)
                continue;
            if (!IsShut(Kept.MoverAt(i)))
            {
                bNo[i] = 1;
                continue;
            }
            d = Dist(Kept.MoverAt(i).Location);
            if (d < REACH && (best < 0 || d < bestd) && (door < 0 || d < doord))
            {
                door = i;
                doord = d;
            }
        }
        if (door < 0 || (Gates.BlocksWay(Kept.MoverAt(door)) && Allowed(Kept.MoverAt(door).Tag)))
            break;
        bNo[door] = 1;
        door = -1;
        tries++;
    }
    if (door >= 0)
    {
        i = CounterFor(Kept.MoverAt(door).Tag);
        if (i < 0)
        {
            Mgr.LogMsg("solve: door "$Kept.MoverAt(door).Tag$" ("$Kept.MoverAt(door).Name$") at "$int(doord));
            DueTag = Kept.MoverAt(door).Tag;
            DueAt = Mgr.Level.TimeSeconds + OPEN_AFTER;
            World.MakeUp(SentBy(DueTag));
            return true;
        }
        best = i;
        bestd = doord;
    }
    if (best < 0)
    {
        Mgr.LogMsg("solve: nothing near, "$tries$" doors looked at");
        return false;
    }
    Mgr.LogMsg("solve: "$Counts.CName[best]$" at "$int(bestd));
    Counts.Finish(best);
    return true;
}

// What should have opened it did not: it has been set off before, or waits for more.
function OpenDoor()
{
    local Mover m;

    foreach Mgr.AllActors(class'Mover', m, DueTag)
        if (IsShut(m))
        {
            Mgr.LogMsg("solve: "$m.Name$" opened itself");
            if (!m.IsInState(m.InitialState))
                m.GotoState(m.InitialState);
            m.Enable('Trigger');
            m.Trigger(Mgr.Player, Mgr.Player);
        }
    DueTag = '';
}

// Stands where the map has it and something can move it away.
function bool IsShut(Mover m)
{
    local string s;

    if (m == None || m.bDeleteMe || m.Tag == '' || m.Tag == m.Class.Name || m.KeyNum != 0 || m.bInterpolating || m.bDelaying
        || m.Group == 'CoopHeld' || m.IsA('GridMover')
        || (m.InitialState != 'TriggerToggle' && m.InitialState != 'TriggerOpenTimed'))
        return false;
    s = Caps(string(m.Tag));
    return InStr(s, "TRAP") < 0 && InStr(s, "DROP") < 0 && InStr(s, "COLLAPS") < 0 && InStr(s, "CRUSH") < 0;
}

function float Dist(vector at)
{
    local float d;
    local vector hit, n;

    d = VSize(at - Mgr.Player.Location);
    if (d < REACH && Mgr.Trace(hit, n, at, Mgr.Player.Location, false) != None && VSize(hit - at) > 150)
        d *= HIDDEN;
    return d;
}

// The nearest of what sets it off and still can, and of the doors it opens.
function float CounterDist(int c)
{
    local Actor a;
    local Mover m;
    local float best;

    best = 2 * REACH;
    foreach Mgr.AllActors(class'Actor', a)
        if (Dispatcher(a) == None && Counter(a) == None && RoundRobin(a) == None
            && class'CoopExtCounts'.static.SetsOff(a, Kept.Ears[c].Tag) && VSize(a.Location - Mgr.Player.Location) < best)
            best = FMin(best, Dist(a.Location));
    foreach Mgr.AllActors(class'Mover', m, Counts.NextEvent(c))
        best = FMin(best, Dist(m.Location));
    return best;
}

// The unfinished counter or sequence that sends ev, -1: none.
function int CounterFor(name ev)
{
    local int i;

    for (i = 0; i < Counts.NumCounters; i++)
        if (Counts.Unfinished(i) && Counts.NextEvent(i) == ev)
            return i;
    return -1;
}

// ev comes from a dispatcher: all it does belongs to it.
function name SentBy(name ev)
{
    local Dispatcher d;
    local int k;

    foreach Mgr.AllActors(class'Dispatcher', d)
        if (d.Tag != '' && d.Tag != d.Class.Name)
            for (k = 0; k < ArrayCount(d.OutEvents); k++)
                if (d.OutEvents[k] == ev && Allowed(d.Tag))
                    return d.Tag;
    return ev;
}

// Nothing that follows from ev takes the players elsewhere or into a fight.
function bool Allowed(name ev)
{
    local Actor a;
    local name Todo[64];
    local int i, k, n;

    if (ev == '')
        return false;
    Todo[n++] = ev;
    for (i = 0; i < n; i++)
        foreach Mgr.AllActors(class'Actor', a, Todo[i])
        {
            if (a.IsA('TriggerChangeLevel') || a.IsA('M212ChangeLevel') || a.IsA('TriggerEndDemo') || a.IsA('BossEncounterTrigger')
                || a.IsA('DuelTrigger') || a.IsA('SpellLessonTrigger') || a.IsA('SpellChallengeTrigger') || a.IsA('HarryToGoyleTrigger'))
                return false;
            if (Dispatcher(a) != None)
            {
                for (k = 0; k < ArrayCount(Dispatcher(a).OutEvents); k++)
                    if (!class'CoopExtWorld'.static.AddTodo(Todo, n, Dispatcher(a).OutEvents[k]))
                        return false;
            }
            else if (Mover(a) != None && !class'CoopExtWorld'.static.AddTodo(Todo, n, a.Event))
                return false;
        }
    return true;
}
