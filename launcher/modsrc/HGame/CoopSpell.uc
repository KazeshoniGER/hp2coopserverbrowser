//================================================================================
// CoopSpell - injected replacement of baseSpell.
// Broadcasts every spell projectile fired by the LOCAL harry so the peer can
// spawn the same projectile from its puppet. The replicated projectile then
// interacts with the peer's world on its own (opens chests, hits triggers,
// damages enemies) - spell effects sync naturally through the game code.
// Loop safety: peer-spawned projectiles have the puppet as caster (never the
// local harry), and bApplyingRemote is held while they are created.
//================================================================================

class CoopSpell injects baseSpell;

function InitSpell(Actor CastedBy, Actor CastedAt, optional Vector CastedAtOffset, optional float CastedChargeAmount, optional baseWand CastedFromWand)
{
    local CoopManager mgr;

    Super.InitSpell(CastedBy, CastedAt, CastedAtOffset, CastedChargeAmount, CastedFromWand);

    foreach AllActors(class'CoopManager', mgr)
        break;
    // HP2 Coop Launcher: other casters (the duel opponent) for HP2CoopExt
    if (CastedBy != Level.PlayerHarryActor)
    {
        if (mgr != None && mgr.GetExt() != None)
            mgr.GetExt().OtherSpell(self, CastedBy);
        return;
    }
    if (mgr != None && !mgr.bApplyingRemote)
        mgr.BroadcastSpell(self);
}

// HP2 Coop Launcher: a spell bounced off a shield (duels, HP2CoopExt)
function Reflect(Actor aNewOwner, float fNewCharge, float fNewSpeed)
{
    local CoopManager mgr;

    Super.Reflect(aNewOwner, fNewCharge, fNewSpeed);
    foreach AllActors(class'CoopManager', mgr)
        break;
    if (mgr != None && mgr.GetExt() != None)
        mgr.GetExt().SpellReflected(self, aNewOwner);
}

// HP2 Coop Launcher: hits in a duel the partner only watches (HP2CoopExt)
function ProcessTouch(Actor Other, Vector HitLocation)
{
    local CoopManager mgr;
    local HChar pushed;
    local CoopPuppet by;
    local vector away;

    foreach AllActors(class'CoopManager', mgr)
        break;
    if (mgr != None && mgr.GetExt() != None && mgr.GetExt().ShowOnlySpell(self))
        return;
    // an enemy the partner's game runs: the hit's effects as the game shows
    // them, but none of the spell's handlers (OnSpellHitHPawn does the
    // damage): that is done in the partner's game, where it flies too
    if (mgr != None && mgr.GetExt() != None && Other != None && Other != Owner
        && Other.IsA('HPawn') && mgr.GetExt().HitShownOnly(Other))
    {
        CreateHitEffects(Other, HitLocation);
        SetPhysics(PHYS_None);
        OnSpellShutdown();
        Destroy();
        return;
    }
    pushed = HChar(Other);
    by = CoopPuppet(Owner);
    Super.ProcessTouch(Other, HitLocation);
    // (the game pushes it away from this game's player: HChar.HandleSpellFlipendo)
    if (by != None && spellFlipendo(self) != None && pushed != None && !pushed.bDeleteMe && pushed.bFlipPushable
        && pushed.Physics == PHYS_Falling)
    {
        away = Normal(pushed.Location - by.Location) * pushed.fFlipPushForceXY;
        away.Z = pushed.Velocity.Z;
        pushed.Velocity = away;
    }
}

function CreateHitEffects(Actor ActorHit, Vector vHitLocation)
{
    local CoopManager mgr;

    Super.CreateHitEffects(ActorHit, vHitLocation);
    foreach AllActors(class'CoopManager', mgr)
        break;
    if (mgr != None && mgr.GetExt() != None)
        mgr.GetExt().SpellHit(self, ActorHit, vHitLocation);
}

// A partner's spell shown with a wand that never cast it: the wand's list
// of cast spells does not know it, so it is not removed from there.
event Destroyed()
{
    local int i;
    local bool bListed;

    if (SpellWand != None)
    {
        for (i = 0; i < SpellWand.NumCastedSpells; i++)
            if (SpellWand.CastedSpellList[i] == self)
                bListed = true;
        if (!bListed)
            SpellWand = None;
    }
    Super.Destroyed();
}

// The game sets the real direction of a duel spell after casting it.
function SetSpellDirection(Vector Dir)
{
    local CoopManager mgr;

    Super.SetSpellDirection(Dir);
    foreach AllActors(class'CoopManager', mgr)
        break;
    if (mgr != None && mgr.GetExt() != None)
        mgr.GetExt().SpellAimed(self);
}
