//================================================================================
// CoopEndFx - the short burst with which an enemy ends that the partner has
// defeated (CoopExtFoes.ShowEnd): on for a moment, then it fades by itself.
//================================================================================

class CoopEndFx extends Info;

const BURST = 0.1;

var ParticleFX Fx[2];

function Begin(class<ParticleFX> a, class<ParticleFX> b)
{
    Fx[0] = Spawn(a);
    if (b != None)
        Fx[1] = Spawn(b);
    SetTimer(BURST, false);
}

event Timer()
{
    local int i;

    for (i = 0; i < ArrayCount(Fx); i++)
        if (Fx[i] != None)
            Fx[i].Shutdown();
    Destroy();
}
