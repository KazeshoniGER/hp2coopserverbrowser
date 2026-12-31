//================================================================================
// CoopFlipendo - the partner's Flipendo as our game shows it. It does all that
// a Flipendo does, but pushes no block: the partner's game has pushed it and
// tells us where it goes (HP2CoopExt, CoopExtWorld). Pushed here as well, a
// moment later, it would set off from halfway, or to another side.
//================================================================================

class CoopFlipendo extends spellFlipendo;

function bool IsRelevantToMover()
{
    return false;
}
