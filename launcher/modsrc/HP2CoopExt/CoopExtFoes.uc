//================================================================================
// CoopExtFoes - the same enemies for both players.
//
// Each enemy belongs to the player nearer to it: that game moves it (its
// enemy goes after that player there) and sends where it is, which way it
// looks, how it moves and its health (EN). The other game puts its copy
// there, so both see the enemy where it fights. Health only goes down. An
// enemy that dies in one game dies in the other too (ED); a partner who
// comes onto our map gets the dead ones. Spells already fly in both games
// (CoopManager), so either player can hit any enemy.
//
// From the partner only: names of enemies of this map, numbers in range, a
// place near where our copy is. Nothing is spawned.
//================================================================================

class CoopExtFoes extends Object;

const MAX_FOES = 128;
const SEND_EVERY = 0.15;
const KEEPALIVE = 1.0;        // an enemy of ours goes again at least this often
const OWN_MARGIN = 150.0;     // nearer by this much before an enemy changes sides
const SEND_BATCH = 16;
const SNAP_DIST = 400.0;      // further off than this: put it there at once
const MAX_JUMP = 2500.0;      // a place from the partner this far off is not taken
const FOE_RATE = 200.0;
const FOE_BURST = 300.0;

var CoopManager Mgr;
var CoopExtMatch Match;
var LevelInfo ForLevel;

var HChar Foes[128];
var string FName[128];
var byte bMine[128];          // nearer to our player: we send it
var byte bGone[128];          // died (here or at the partner's)
var byte bGoneSent[128];
var vector SentLoc[128];
var int SentYaw[128], SentHealth[128];
var float SentAt[128];
var int NumFoes;
var float ScanAt, ListAt;
var bool bPartnerHere;
var float Tokens, TokensAt;

function Init(CoopManager m, CoopExtMatch ma)
{
    Mgr = m;
    Match = ma;
    LevelReset();
}

function LevelReset()
{
    ForLevel = None;
    NumFoes = 0;
    ScanAt = 0;
    ListAt = 0;
    bPartnerHere = false;
}

static function bool IsFoe(Actor a)
{
    return a.IsA('firecrab') || a.IsA('CornishPixie') || a.IsA('GNOME') || a.IsA('Spider')
        || a.IsA('orangesnail') || a.IsA('Bowtruckle') || a.IsA('Horklumps') || a.IsA('Imp')
        || a.IsA('SpikyPlant') || a.IsA('Tentacula');
}

function int FindFoe(string s)
{
    local int i;

    for (i = 0; i < NumFoes; i++)
        if (FName[i] == s)
            return i;
    return -1;
}

// New enemies (spawned during play) join the list.
function AddNew()
{
    local HChar c;
    local int i;

    foreach Mgr.AllActors(class'HChar', c)
    {
        if (NumFoes >= MAX_FOES)
            break;
        if (!IsFoe(c))
            continue;
        for (i = 0; i < NumFoes; i++)
            if (Foes[i] == c)
                break;
        if (i < NumFoes)
            continue;
        Foes[NumFoes] = c;
        FName[NumFoes] = string(c.Name);
        bMine[NumFoes] = byte(VSize(c.Location - Mgr.Player.Location) <= VSize(c.Location - Mgr.RLoc));
        bGone[NumFoes] = 0;
        bGoneSent[NumFoes] = 0;
        SentAt[NumFoes] = -100;
        NumFoes++;
    }
}

function bool PartnerHere()
{
    return Mgr.bConnected && Mgr.RemoteMap == Mgr.MapName()
        && Mgr.Level.TimeSeconds - Mgr.LastRecvTime < 2.0
        && !Match.Playing() && !Match.Watching();
}

static function int YawDiff(int a, int b)
{
    local int d;

    d = (a - b) & 65535;
    if (d > 32768)
        d = 65536 - d;
    return d;
}

function Tick(float dt)
{
    local int i, sent;
    local HChar p;
    local float now, dMe, dPa;
    local bool here;

    if (Mgr.Player == None)
        return;
    now = Mgr.Level.TimeSeconds;
    if (ForLevel != Mgr.Level)
    {
        LevelReset();
        ForLevel = Mgr.Level;
    }
    if (now >= ListAt)
    {
        ListAt = now + 2.0;
        AddNew();
    }
    if (now < ScanAt)
        return;
    ScanAt = now + SEND_EVERY;
    here = PartnerHere();
    if (here && !bPartnerHere)
        for (i = 0; i < NumFoes; i++)
            bGoneSent[i] = 0;   // the partner gets the dead ones again
    bPartnerHere = here;
    for (i = 0; i < NumFoes; i++)
    {
        p = Foes[i];
        if (bGone[i] == 0 && (p == None || p.bDeleteMe))
            bGone[i] = 1;
        if (bGone[i] != 0)
        {
            if (here && bGoneSent[i] == 0 && sent < SEND_BATCH)
            {
                bGoneSent[i] = 1;
                Mgr.SendPeer("ED|"$FName[i]);
                sent++;
            }
            continue;
        }
        if (!here || p.bHidden || Mgr.InCutscene())
            continue;
        dMe = VSize(p.Location - Mgr.Player.Location);
        dPa = VSize(p.Location - Mgr.RLoc);
        if (bMine[i] != 0 && dMe > dPa + OWN_MARGIN)
            bMine[i] = 0;
        else if (bMine[i] == 0 && dPa > dMe + OWN_MARGIN)
            bMine[i] = 1;
        if (bMine[i] == 0 || sent >= SEND_BATCH)
            continue;
        if (VSize(p.Location - SentLoc[i]) < 10.0 && YawDiff(p.Rotation.Yaw, SentYaw[i]) < 1000
            && p.Health == SentHealth[i] && now - SentAt[i] < KEEPALIVE)
            continue;
        SentLoc[i] = p.Location;
        SentYaw[i] = p.Rotation.Yaw & 65535;
        SentHealth[i] = p.Health;
        SentAt[i] = now;
        Mgr.SendPeer("EN|"$FName[i]$"|"$int(p.Location.X)$"|"$int(p.Location.Y)$"|"$int(p.Location.Z)
            $"|"$SentYaw[i]$"|"$int(p.Velocity.X)$"|"$int(p.Velocity.Y)$"|"$int(p.Velocity.Z)$"|"$p.Health);
        sent++;
    }
}

// EN / ED from the partner. True if it was one of ours.
function bool PeerMessage(out string parts[24], int n)
{
    local int i, h;
    local HChar p;
    local vector L, V;
    local rotator R;
    local float d;

    if (parts[2] != "EN" && parts[2] != "ED")
        return false;
    if (n < 4 || Mgr.Player == None || ForLevel != Mgr.Level || !PartnerHere())
        return true;
    Tokens = FMin(FOE_BURST, Tokens + (Mgr.Level.TimeSeconds - TokensAt) * FOE_RATE);
    TokensAt = Mgr.Level.TimeSeconds;
    if (Tokens < 1)
        return true;
    Tokens -= 1;
    i = FindFoe(parts[3]);
    if (i < 0 || bGone[i] != 0)
        return true;
    p = Foes[i];
    if (p == None || p.bDeleteMe)
        return true;
    if (parts[2] == "ED")
    {
        bGone[i] = 1;
        bGoneSent[i] = 1;
        Mgr.LogMsg("enemy "$FName[i]$" defeated in "$Mgr.RemoteName$"'s game");
        p.Destroy();
        return true;
    }
    if (n < 12 || bMine[i] != 0 || Mgr.InCutscene())
        return true;
    L.X = class'CoopManager'.static.PeerFloat(parts[4], 1000000);
    L.Y = class'CoopManager'.static.PeerFloat(parts[5], 1000000);
    L.Z = class'CoopManager'.static.PeerFloat(parts[6], 1000000);
    d = VSize(L - p.Location);
    if (d > MAX_JUMP)
        return true;
    if (d > SNAP_DIST)
        p.SetLocation(L);
    else if (d > 24.0)
        p.SetLocation(p.Location + (L - p.Location) * 0.5);
    R = p.Rotation;
    R.Yaw = int(parts[7]) & 65535;
    p.SetRotation(R);
    p.DesiredRotation = R;
    V.X = class'CoopManager'.static.PeerFloat(parts[8], 3000);
    V.Y = class'CoopManager'.static.PeerFloat(parts[9], 3000);
    V.Z = class'CoopManager'.static.PeerFloat(parts[10], 3000);
    p.Velocity = V;
    // down only, and not to 0: dying is ED (the game's own death)
    h = Clamp(int(parts[11]), 1, 100000);
    if (h < p.Health)
        p.Health = h;
    return true;
}
