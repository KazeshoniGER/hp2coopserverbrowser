//================================================================================
// CoopExtHazards - the map's own dangers paced by the host.
//
// Whomping Willow (CoopWhompRoot): each strike the host's root begins comes
// as WW; the guest's root of the same tree does that strike at the same
// timing stage.
//
// From the partner only: the host's word, the name of a willow placed in
// this map, a root number 1..3, a stage this
// root has. Nothing is spawned.
//================================================================================

class CoopExtHazards extends Object;

const HZ_RATE = 30.0;
const HZ_BURST = 60.0;

var CoopManager Mgr;
var float Tokens, TokensAt;

function Init(CoopManager m)
{
    Mgr = m;
}

function bool PeerMessage(out string parts[24], int n)
{
    local WhompWRController r;
    local int root, stage;

    if (parts[2] != "WW")
        return false;
    if (n < 6 || Mgr.bIsHost || !Mgr.PartnerOnMap())
        return true;
    Tokens = FMin(HZ_BURST, Tokens + (Mgr.Level.TimeSeconds - TokensAt) * HZ_RATE);
    TokensAt = Mgr.Level.TimeSeconds;
    if (Tokens < 1)
        return true;
    Tokens -= 1;
    root = int(parts[4]);
    stage = int(parts[5]);
    if (root < 1 || root > 3 || stage < 0 || stage > 9)
        return true;
    foreach Mgr.AllActors(class'WhompWRController', r)
        if (r.tree != None && string(r.tree.Name) == parts[3] && r.WhichRoot == root)
        {
            // a stage without a timing would stop the root for good
            if (r.tree.GetUpAnimRate(root, stage) > 0)
                r.CoopHostStrike(stage);
            break;
        }
    return true;
}
