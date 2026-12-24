//================================================================================
// CoopCountEar - has the Tag of a counter or of a sequence of steps
// (CoopExtCounts) and remembers what has just set it off. The counter itself
// goes on counting as always; a sequence waits at a step that does nothing
// (REST) until CoopExtCounts has found out whether this one counts.
//================================================================================

class CoopCountEar extends Info;

var Counter Of;
var RoundRobin Robin; // ... or this,
var int Step;        // ... and how far it is
var int Extra;       // what has counted in the partner's game only
var string Heard[8]; // a name (CoopExtSpawns.IdOf), "": not known who
var int NumHeard;

const REST = 15;

function Take(RoundRobin r)
{
    Robin = r;
    Step = r.i;
    r.i = REST;
}

function GiveBack()
{
    Robin.i = Step;
}

function Advance(Pawn by)
{
    Robin.i = Step;
    Robin.Trigger(by, by);
    Step = Robin.i;
    Robin.i = REST;
}

event Trigger(Actor Other, Pawn EventInstigator)
{
    local Despawner d;
    local HPawn p;

    if (NumHeard >= ArrayCount(Heard))
        return;
    Heard[NumHeard] = "";
    if (class'CoopExtCounts'.static.SetsOff(Other, Tag))
        Heard[NumHeard] = class'CoopExtSpawns'.static.IdOf(Other);
    // a gnome thrown out names nobody: the one that is just vanishing
    else if (Other == None)
        foreach AllActors(class'Despawner', d)
            if (d.EventName == Tag)
                foreach d.TouchingActors(class'HPawn', p)
                    if (p.bDespawnable && !p.bDespawned)
                        Heard[NumHeard] = class'CoopExtSpawns'.static.IdOf(p);
    NumHeard++;
}
