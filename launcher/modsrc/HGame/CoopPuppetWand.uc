//================================================================================
// CoopPuppetWand - HP2 Coop Launcher: the partner figure's wand on models
// with their own wand bone (retargeted characters). The engine draws a
// pawn's weapon at its 'WeaponRight' bone, like Harry's own wand; this one
// only exists to be drawn: no pickup, no collision, no spells.
//================================================================================

class CoopPuppetWand extends Weapon;

function PostBeginPlay()
{
    Super.PostBeginPlay();
    GotoState('');   // never a pickup
}

defaultproperties
{
    ThirdPersonMesh=SkeletalMesh'HPModels.WandMesh'
    bCollideActors=False
    bCollideWorld=False
    bBlockActors=False
    bBlockPlayers=False
    RemoteRole=ROLE_None
}
