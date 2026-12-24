//================================================================================
// CoopDoorWait - stands in for a door that waits for both players
// (CoopExtGates): it has the door's Tag and remembers that something wanted
// to move the door meanwhile.
//================================================================================

class CoopDoorWait extends Info;

var bool bFired;
var bool bToggle;    // a second event takes the first one back

event Trigger(Actor Other, Pawn EventInstigator)
{
    bFired = !(bToggle && bFired);
}
