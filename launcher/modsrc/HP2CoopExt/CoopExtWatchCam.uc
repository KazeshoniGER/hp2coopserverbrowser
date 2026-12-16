//================================================================================
// CoopExtWatchCam - the view while watching the partner's duel or
// Quidditch match (CoopExtMatch). This camera (bAlwaysTick) shows what the
// partner's camera shows (bFixed: FixLoc, FixRot, sent by the partner's
// game, carried on with FixVel since FixAt until the next one comes), else
// it follows the partner's figure: from behind it, a little above, looking
// towards LookTo or where it faces.
//================================================================================

class CoopExtWatchCam extends Actor;

var Actor Focus;      // the partner's figure
var Actor LookTo;     // optional: the opponent
var float Dist, Up;
var bool bFixed;
var vector FixLoc, FixVel;
var rotator FixRot;
var float FixAt;
var float FixBlend;

event Tick(float dt)
{
    local vector dir, want, aim, from, HitLocation, HitNormal;
    local float blend;
    local rotator r;

    blend = FClamp(dt * FixBlend, 0.0, 1.0);
    if (bFixed)
    {
        want = FixLoc + FixVel * FClamp(Level.TimeSeconds - FixAt, 0.0, 0.3);
        if (VSize(want - Location) > 500.0)
            SetLocation(want);
        else
            SetLocation(Location + (want - Location) * blend);
        r = rotator(vector(Rotation) + (vector(FixRot) - vector(Rotation)) * blend);
        r.Roll = FixRot.Roll;
        SetRotation(r);
        return;
    }
    if (Focus == None)
        return;
    if (LookTo != None && VSize(LookTo.Location - Focus.Location) > 10.0)
        dir = Normal((LookTo.Location - Focus.Location) * vect(1,1,0));
    else
        dir = vector(Focus.Rotation);
    want = Focus.Location - dir * Dist + vect(0,0,1) * Up;
    // never behind a wall or the edge of the stage: stop in front of it
    from = Focus.Location + vect(0,0,40);
    if (Trace(HitLocation, HitNormal, want, from, false) != None)
        want = HitLocation + HitNormal * 12.0;
    blend = FClamp(dt * 4.0, 0.0, 1.0);
    if (VSize(want - Location) > 2000.0)
        SetLocation(want);
    else
        SetLocation(Location + (want - Location) * blend);
    aim = Focus.Location + vect(0,0,30);
    if (LookTo != None)
        aim = (aim + LookTo.Location) * 0.5;
    SetRotation(rotator(aim - Location));
}

defaultproperties
{
    DrawType=DT_None
    bHidden=True
    bCollideActors=False
    bCollideWorld=False
    bBlockActors=False
    bBlockPlayers=False
    Physics=PHYS_None
    bAlwaysTick=True
    bStasis=False
    RemoteRole=ROLE_None
    Dist=150.0
    Up=110.0
    FixBlend=8.0
}
