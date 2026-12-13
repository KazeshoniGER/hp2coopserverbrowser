//================================================================================
// CoopWandProp - HP2 Coop Launcher: a visible wand for character models that
// have no 'WeaponRight' bone (only Harry, Goyle and Draconia have one, so the
// engine cannot draw the real wand on the others). Attached to the right hand
// with the offset of Harry's weapon bone. Purely visual: no collision.
//================================================================================

class CoopWandProp extends Accessory;

// Grip offset in the hand's frame (Harry's pose scaled to this hand).
var vector GripOffset;
// Character id the wand was set up for.
var string CharId;

defaultproperties
{
    DrawType=DT_Mesh
    Mesh=SkeletalMesh'HPModels.WandMesh'
    bCollideActors=False
    bCollideWorld=False
    bBlockActors=False
    bBlockPlayers=False
    bProjTarget=False
    RemoteRole=ROLE_None
    bNoSmooth=False
}
