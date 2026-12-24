//================================================================================
// CoopSpawnEar - has taken over the Tag of the map's SpawnThingies of one
// name (CoopExtSpawns) and sets them off. Saved with the level, as the
// SpawnThingies have no Tag any more.
//================================================================================

class CoopSpawnEar extends Info;

var SpawnThingy Of[8];
var int NumOf;
var bool bGoods;       // creatures or items: each time counts
var int Ours;          // set off so often in our game,
var int Theirs;        // ... in the partner's
var int Shown;         // ... and so often it has happened here
var int Told;          // Ours as the partner knows it
var bool bOldTaken;    // the partner has told what it had before we met
var int Far, FarOld;   // host: so often the guest says, too far away to believe it yet
                       // (FarOld: before we met),
var int Skip;          // ... and so many of theirs, from before we met, do not count here
var bool bNewLink;     // host: the guest's connection is new: do they still count from there?
var float HoldAt;      // a cutscene runs: what only the partner had waits since then

event Trigger(Actor Other, Pawn EventInstigator)
{
    Ours++;
    // (or it has happened here with the partner's)
    if (Ours > Shown)
        Show(Other, EventInstigator, false);
}

// (beans and the like are pawns, too)
static function bool IsCreature(class<Actor> c)
{
    return ClassIsChildOf(c, class'HPawn') && !ClassIsChildOf(c, class'HProp');
}

function bool Creatures()
{
    local int i;

    for (i = 0; i < NumOf; i++)
        if (Of[i] != None && IsCreature(Of[i].SpawnClass))
            return true;
    return false;
}

function Show(Actor Other, Pawn EventInstigator, bool bCreaturesOnly)
{
    local int i;

    Shown++;
    for (i = 0; i < NumOf; i++)
        if (Of[i] != None && (!bCreaturesOnly || IsCreature(Of[i].SpawnClass)))
            class'CoopExtSpawns'.static.Fire(Of[i], Shown, Other, EventInstigator);
}

defaultproperties
{
    bHidden=True
}
