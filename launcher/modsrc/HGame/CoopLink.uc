//================================================================================
// CoopLink - the co-op mod's connection to the partner's game.
//
// The launcher carries the packets (127.0.0.1, fixed ports); they may get
// lost or change places on the way. Two kinds of messages:
//   streams   the newest value counts (position, a foe's pose). A newer one
//             replaces an older one that still waits; a lost one is not
//             sent again.
//   reliable  everything else. Numbered per channel, confirmed by the
//             partner, sent again until then, delivered once and in order.
//             A gap in one channel does not hold up the others.
//
// Packet:   PROTO|H|epoch|partner's epoch|next,mask per channel|number|map
//           one message per line: body, or R|channel|number|body
// Epoch:    a higher number for each connection (each level and loaded save
//           makes a new link). What was meant for an older epoch is dropped,
//           so nothing from before a load reaches the new level.
// Reading:  the engine hands us one packet per frame (ReceivedText); Pump
//           reads the rest. Not RMODE_Manual: this engine then writes its
//           "data is waiting" flag over a pointer of its own and hangs.
// Launcher: PROTO|L|... is a packet of its own, never from the partner.
//================================================================================

class CoopLink extends UdpLink;

const GUEST_PORT = 7778;     // the joining game's own port
const LAUNCHER_PORT = 7779;  // the host's launcher sends from here

const PKT_MAX = 1000;        // characters, well under the tunnel's 1500 bytes
const LINES_MAX = 48;        // messages per packet
const BODY_MAX = 850;        // characters of one message: with the header it must fit a packet
const READ_MAX = 32;         // packets read per frame
const MSG_RATE = 400.0;       // messages a second we take from the partner
const MSG_BURST = 400.0;
const MSG_FRAME = 128;       // ... and per frame: a flood cannot freeze the game
const RARE_RATE = 30.0;      // costly messages (CoopManager.IsCostly) a second
const RARE_BURST = 120.0;
const FLUSH_CHARS = 3000;    // characters per flush, all packets together
const FLUSH_EVERY = 0.03;

const CHANNELS = 4;          // CH_WORLD ... CH_SESSION
const CH_WORLD = 0;          // events, spawns, spells, items
const CH_SCENE = 1;          // cutscenes
const CH_STOCK = 2;          // the shared stock
const CH_SESSION = 3;        // loading, saving, votes, everything else

const OUT_SLOTS = 160;       // reliable messages waiting for their confirmation
const WINDOW = 30;           // open numbers per channel (bits of the mask)
const HOLD_SLOTS = 120;      // CHANNELS * WINDOW
const RESEND_FIRST = 0.25;   // before the first measured round trip
const RESEND_MIN = 0.08;
const RESEND_MAX = 0.6;
const GIVE_UP = 5.0;         // unconfirmed this long although the partner is there
const BROKEN = 10.0;         // ... and nothing got through since then
const RESYNC_EVERY = 2.0;
const RESYNC_MAX = 5;        // more than this in RESYNC_SPAN: it does not work
const RESYNC_SPAN = 30.0;
const BROKEN_PAUSE = 5.0;    // then: silence this long, so both games wait and start anew
const EPOCH_EVERY = 0.5;     // the partner's epoch changes at most this often
const BYE_EVERY = 0.3;       // good-bye again (one burst of losses must not take them all)
const BYE_TIMES = 5;
const EPOCH_LATE = 3.0;      // an older epoch counts only after this much silence

const STREAMS = 96;

var CoopManager mgr;
var IpAddr RemoteAddr;
var bool bRemoteKnown;
var bool bGuest;

var float Clock;             // own time: goes on while the game is paused
var float FlushAt;
var float HeardAt;           // last packet for our present epoch
var bool bAckDue;

var int Epoch, PeerEpoch;
var int RetiredEpoch;        // the partner said good-bye in it
var float EpochAt;           // when PeerEpoch changed
var float PeerHeardAt;       // last packet from PeerEpoch, for any epoch of ours
var int PktNo, PeerPkt;      // number of our last packet, of the partner's newest
var float BrokenUntil;

// reliable, to the partner (in order of sending)
var string OutBody[160];
var int OutChan[160];
var int OutNum[160];
var float OutSentAt[160];    // < 0: not sent yet
var float OutAge[160];       // since the first send, while the partner was there
var int OutTries[160];
var int NumOut;
var int NextNum[4];
var bool bMapLost;             // our map message was given up unconfirmed
var string ResyncDue;        // why, "": none
var float ResyncAt, ResyncSpanAt;
var int ResyncsInSpan;
var float MsgTokens, RareTokens;
var int MsgFrame;            // messages taken this frame
var float StuckFor;          // since a resync without any confirmation

// reliable, from the partner
var int WantNum[4];
var string HoldBody[120];
var int HoldNum[120];

// streams, to the partner
var string StKey[96];
var string StBody[96];
var int NextStream;

// the packet being built
var string Pkt;
var int PktLines;
var int FlushSize;
var bool bLeaving;           // only says good-bye any more
var float ByeIn;
var int Byes;
var bool bLast;              // no budget: there is no next flush

// for the log
var int CntPkts, CntChars, CntResent, CntResync, CntReadFull, CntReadMost, CntRefused, CntDropped;

function Init(CoopManager m)
{
    mgr = m;
    LinkMode = MODE_Text;
    MsgTokens = MSG_BURST;
    RareTokens = RARE_BURST;
    NewEpoch();
}

function bool StartHost(int port)
{
    local int bound;

    bRemoteKnown = false;
    bound = BindPort(port, false);
    if (bound == 0)
    {
        mgr.LogMsg("failed to bind UDP port "$port);
        mgr.ShowMsg(mgr.MsgPortFailed);
        return false;
    }
    mgr.LogMsg("hosting on UDP port "$bound$", waiting for a player...");
    mgr.ShowMsg(mgr.MsgWaiting);
    return true;
}

function bool StartClient(string ip, int port)
{
    local int bound;

    bGuest = true;
    if (!StringToIpAddr(ip, RemoteAddr))
    {
        mgr.LogMsg("bad IP address: "$ip$" (use numeric form, e.g. 192.168.1.5)");
        return false;
    }
    RemoteAddr.Port = port;
    bRemoteKnown = true;

    // the launcher only listens to this port
    bound = BindPort(GUEST_PORT, !mgr.bLoopbackOnly);
    if (bound == 0)
    {
        mgr.LogMsg("failed to bind a local UDP port");
        mgr.ShowMsg(mgr.MsgPortFailed);
        return false;
    }
    mgr.LogMsg("connecting to "$ip$":"$port$" (local port "$bound$")...");
    return true;
}

// ---------------------------------------------------------------------------
// Epoch
// ---------------------------------------------------------------------------

// Quarter seconds of the PC's clock, so a later one is higher (it starts
// over after 16 years).
function NewEpoch()
{
    local int e;

    e = ((Level.Year & 15) * 372 + Level.Month * 31 + Level.Day) * 86400 * 4;
    e += ((Level.Hour * 60 + Level.Minute) * 60 + Level.Second) * 4 + Level.Millisecond / 250;
    Epoch = Max(e, Epoch + 1);
    ResetIn();
}

function ResetIn()
{
    local int i;

    for (i = 0; i < CHANNELS; i++)
        WantNum[i] = 1;
    for (i = 0; i < HOLD_SLOTS; i++)
    {
        HoldNum[i] = 0;
        HoldBody[i] = "";
    }
}

function ResetOut()
{
    local int i;

    for (i = 0; i < NumOut; i++)
    {
        if (Left(OutBody[i], 4) == "MAP|")
            bMapLost = true;
        OutBody[i] = "";
    }
    NumOut = 0;
    for (i = 0; i < CHANNELS; i++)
        NextNum[i] = 0;
    for (i = 0; i < STREAMS; i++)
    {
        StKey[i] = "";
        StBody[i] = "";
    }
}

// The partner's epoch in a packet. False: a late packet from an old one.
function bool TakeEpoch(int e)
{
    local bool bChanged;

    if (e <= 0 || e == RetiredEpoch)
        return false;
    if (e == PeerEpoch)
        return true;
    bChanged = PeerEpoch != 0;
    if (bChanged)
    {
        // (a clock set back: the lower number counts once the other is silent)
        if (Clock - EpochAt < EPOCH_EVERY || (e < PeerEpoch && Clock - PeerHeardAt < EPOCH_LATE))
            return false;
        // a new level or save over there, or it started over: it knows
        // nothing of what we sent
        ResetOut();
        ResetIn();
    }
    PeerEpoch = e;
    PeerPkt = 0;
    EpochAt = Clock;
    bAckDue = true;
    if (bChanged)
        mgr.OnLinkResync();
    return true;
}

// The partner said good-bye: what still arrives from that game is old.
function RetirePeer()
{
    RetiredEpoch = PeerEpoch;
}

// Nothing gets through: silence for a while. Both games then wait for each
// other as after a drop-out and start with new epochs.
function GoSilent()
{
    BrokenUntil = Clock + BROKEN_PAUSE;
    ResyncDue = "";
    ResyncsInSpan = 0;
    StuckFor = 0.0;
    ResetOut();
    NewEpoch();
    mgr.OnLinkBroken();
}

// Something never got through: both sides start over. Done by Pump, not in
// the middle of a packet, and not over and over.
function Resync(string why)
{
    if (ResyncDue == "")
        ResyncDue = why;
}

function DoResync()
{
    local string why;

    why = ResyncDue;
    ResyncDue = "";
    ResyncAt = Clock;
    if (Clock - ResyncSpanAt > RESYNC_SPAN)
    {
        ResyncSpanAt = Clock;
        ResyncsInSpan = 0;
    }
    if (++ResyncsInSpan > RESYNC_MAX)
    {
        GoSilent();
        return;
    }
    CntResync++;
    mgr.LogMsg("link: starting over ("$why$")");
    ResetOut();
    NewEpoch();
    mgr.OnLinkResync();
}

// ---------------------------------------------------------------------------
// Sending
// ---------------------------------------------------------------------------

function SendStream(string key, string body)
{
    local int i, empty;

    if (!bRemoteKnown)
        return;
    empty = -1;
    for (i = 0; i < STREAMS; i++)
    {
        if (StKey[i] == key)
        {
            StBody[i] = body;
            return;
        }
        if (empty < 0 && StKey[i] == "")
            empty = i;
    }
    if (empty < 0)
        return;   // full: this value is skipped, the next one comes soon
    StKey[empty] = key;
    StBody[empty] = body;
}

function SendReliable(int chan, string body)
{
    if (!bRemoteKnown)
        return;
    if (ResyncDue != "")   // about to start over anyway
    {
        if (Left(body, 4) == "MAP|")
            bMapLost = true;
        return;
    }
    // (too long for a packet: it would never arrive, and the link would
    // start over again and again)
    if (Len(body) > BODY_MAX)
    {
        mgr.LogMsg("link: message too long ("$Left(body, 12)$", "$Len(body)$")");
        return;
    }
    if (NumOut >= OUT_SLOTS)
    {
        Resync("queue full");
        return;
    }
    OutBody[NumOut] = body;
    OutChan[NumOut] = chan;
    NextNum[chan]++;
    OutNum[NumOut] = NextNum[chan];
    OutSentAt[NumOut] = -1.0;
    OutAge[NumOut] = 0.0;
    OutTries[NumOut] = 0;
    NumOut++;
}

// A packet of its own, at once (to our launcher; good-bye).
function SendRaw(string s)
{
    if (bRemoteKnown)
        SendText(RemoteAddr, s);
}

// This link is about to go (new level, load, good-bye) and cannot repeat
// anything later: everything unconfirmed goes out three times now.
function LastWords(optional string line)
{
    local int i, k;

    for (k = 0; k < 3; k++)
    {
        for (i = 0; i < NumOut; i++)
            OutSentAt[i] = -1.0;
        bLast = true;
        Flush();
        bLast = false;
        if (line != "")
            Put(line);
        SendPacket();
        if (NumOut == 0 && line == "")
            return;
    }
}

// Good-bye some more times, then this link ends.
function Leave()
{
    bLeaving = true;
    ByeIn = BYE_EVERY;
}

event Tick(float dt)
{
    if (!bLeaving)
        return;
    ByeIn -= dt;
    if (ByeIn > 0)
        return;
    if (Byes >= BYE_TIMES)
    {
        Destroy();
        return;
    }
    Byes++;
    ByeIn = BYE_EVERY;
    Put("BYE|");
    SendPacket();
}

function string Header()
{
    local int c, i, mask, base, next;
    local string s;

    s = mgr.PROTO$"|H|"$Epoch$"|"$PeerEpoch;
    for (c = 0; c < CHANNELS; c++)
    {
        mask = 0;
        base = c * WINDOW;
        // held back here (see Deliver) counts as received
        next = WantNum[c];
        while (HoldNum[base + next % WINDOW] == next)
            next++;
        for (i = 0; i < WINDOW; i++)
            if (HoldNum[base + i] > next)
                mask = mask | (1 << (HoldNum[base + i] - next - 1));
        s = s$"|"$next$"|"$mask;
    }
    PktNo++;
    return s$"|"$PktNo$"|"$mgr.MapName();
}

function Put(string line)
{
    if (Pkt != "" && (PktLines >= LINES_MAX || Len(Pkt) + Len(line) + 1 > PKT_MAX))
        SendPacket();
    if (Pkt == "")
        Pkt = Header();
    Pkt = Pkt $ Chr(10) $ line;
    PktLines++;
    FlushSize += Len(line) + 1;
}

function SendPacket()
{
    if (Pkt != "" && bRemoteKnown)
    {
        SendText(RemoteAddr, Pkt);
        CntPkts++;
        CntChars += Len(Pkt);
    }
    Pkt = "";
    PktLines = 0;
    bAckDue = false;
}

function float ResendAfter(int tries)
{
    local float t;

    if (mgr.EstPingMs == 0)
        t = RESEND_FIRST;
    else
        t = FClamp(mgr.EstPingMs * 0.0015, RESEND_MIN, RESEND_MAX);
    while (tries > 1 && t < RESEND_MAX)
    {
        t *= 1.5;
        tries--;
    }
    return FMin(t, RESEND_MAX);
}

// Sends what waits: reliable messages first, then our own state, then the
// other streams in turn. What does not fit goes out with the next flush.
function Flush()
{
    local int i, k, first[4];

    // (without a player nothing from the partner could be applied yet)
    if (!bRemoteKnown || mgr.Player == None || Clock < BrokenUntil)
        return;
    FlushAt = Clock;
    FlushSize = 0;
    if (PeerEpoch != 0)
    {
        for (i = 0; i < NumOut && (bLast || FlushSize < FLUSH_CHARS); i++)
        {
            if (first[OutChan[i]] == 0)
                first[OutChan[i]] = OutNum[i];
            if (OutNum[i] - first[OutChan[i]] >= WINDOW)
                continue;   // the partner has no room for it yet
            if (OutSentAt[i] >= 0.0 && Clock - OutSentAt[i] < ResendAfter(OutTries[i]))
                continue;
            if (OutTries[i] > 0)
                CntResent++;
            OutTries[i]++;
            OutSentAt[i] = Clock;
            Put("R|"$OutChan[i]$"|"$OutNum[i]$"|"$OutBody[i]);
        }
    }
    for (i = 0; i < STREAMS; i++)
        if (StKey[i] == "S")
        {
            Put(StBody[i]);
            StKey[i] = "";
            break;
        }
    for (k = 0; k < STREAMS && FlushSize < FLUSH_CHARS; k++)
    {
        i = NextStream;
        NextStream = (NextStream + 1) % STREAMS;
        if (StKey[i] == "")
            continue;
        Put(StBody[i]);
        StKey[i] = "";
    }
    if (Pkt == "" && bAckDue)
        Pkt = Header();
    SendPacket();
}

// The partner's confirmations: everything below next, and the bits of mask.
function TakeAck(int chan, int next, int mask)
{
    local int i, k, d;
    local bool bGone;

    for (i = 0; i < NumOut; i++)
    {
        bGone = false;
        if (OutChan[i] == chan && OutTries[i] > 0)
        {
            d = OutNum[i] - next;
            bGone = d < 0 || (d > 0 && d <= WINDOW && (mask & (1 << (d - 1))) != 0);
        }
        if (bGone)
        {
            StuckFor = 0.0;
            continue;
        }
        if (k != i)
        {
            OutBody[k] = OutBody[i];
            OutChan[k] = OutChan[i];
            OutNum[k] = OutNum[i];
            OutSentAt[k] = OutSentAt[i];
            OutAge[k] = OutAge[i];
            OutTries[k] = OutTries[i];
        }
        k++;
    }
    for (i = k; i < NumOut; i++)
        OutBody[i] = "";
    NumOut = k;
}

// ---------------------------------------------------------------------------
// Receiving
// ---------------------------------------------------------------------------

// From the engine's own tick: the first packet of this frame.
event ReceivedText(IpAddr Addr, string Text)
{
    if (mgr != None && !bLeaving)
        Receive(Addr, Text);
}

function Receive(IpAddr from, string s)
{
    if (FromOurSide(from))
    {
        TakePacket(s);
        return;
    }
    CntRefused++;
    if (CntRefused == 1)
        mgr.LogMsg("link: refused a packet from "$IpAddrToString(from)$" port "$from.Port);
}

// Once per frame (CoopManager.Tick), also while the game is paused.
function Pump(float dt)
{
    local int i, k, n;
    local IpAddr from;
    local string s;

    Clock += dt;
    MsgTokens = FMin(MSG_BURST, MsgTokens + dt * MSG_RATE);
    RareTokens = FMin(RARE_BURST, RareTokens + dt * RARE_RATE);
    for (i = 0; i < CHANNELS; i++)
    {
        Deliver(i);
        if (bDeleteMe || mgr == None)
            return;
    }
    while (n < READ_MAX)
    {
        s = "";
        k = ReadText(from, s);
        if (k <= 0)
            break;
        n++;
        // the engine does not end the text where the packet ends
        Receive(from, Left(s, k));
        if (bDeleteMe || mgr == None)
            return;    // a message ended this connection
    }
    MsgFrame = 0;
    CntReadMost = Max(CntReadMost, n);
    if (n >= READ_MAX)
        CntReadFull++;

    if (Clock - HeardAt < 0.5)
    {
        for (i = 0; i < NumOut; i++)
            if (OutTries[i] > 0)
            {
                OutAge[i] += dt;
                if (OutAge[i] > GIVE_UP)
                {
                    Resync("message "$OutChan[i]$"/"$OutNum[i]$" was never confirmed");
                    break;
                }
            }
        if (NumOut > 0 && CntResync > 0)
        {
            StuckFor += dt;
            if (StuckFor > BROKEN)
            {
                GoSilent();
                return;
            }
        }
    }
    if (ResyncDue != "" && Clock - ResyncAt >= RESYNC_EVERY)
    {
        DoResync();
        if (bDeleteMe || mgr == None)
            return;
    }
    if (Clock - FlushAt >= FLUSH_EVERY)
        Flush();
}

// All co-op traffic goes through the launcher on this PC. The game's port is
// open on every network card and to every local program, so only the
// launcher's own address and port count.
function bool FromOurSide(IpAddr from)
{
    if (mgr.bLoopbackOnly)
    {
        if (from.Addr != 2130706433)   // 127.0.0.1
            return false;
        if (bGuest)
            return from.Port == RemoteAddr.Port;
        if (from.Port != LAUNCHER_PORT)
            return false;
    }
    if (!bRemoteKnown)
    {
        RemoteAddr = from;
        bRemoteKnown = true;
        mgr.OnPeerFound(IpAddrToString(from));
    }
    else if (!bGuest)
        RemoteAddr = from;
    return true;
}

function TakePacket(string s)
{
    local int i, n, c;
    local string line, parts[24];
    local bool bOurs;   // it was sent to our present epoch
    local bool bLate;   // a newer packet came before it

    i = InStr(s, Chr(10));
    if (i < 0)
        i = Len(s);
    line = Left(s, i);
    s = Mid(s, i + 1);

    if (Left(line, Len(mgr.PROTO) + 1) != (mgr.PROTO$"|"))
    {
        if (Left(line, 7) == "HPCOOP|")
            mgr.OnOtherVersion(line);
        return;
    }
    if (Mid(line, Len(mgr.PROTO), 3) == "|L|")
    {
        mgr.OnLauncher(line);
        return;
    }
    if (Clock < BrokenUntil)
        return;
    n = mgr.StrSplit(line, "|", parts);
    if (n < 7 + CHANNELS * 2 || parts[2] != "H" || !TakeEpoch(int(parts[3])))
        return;
    PeerHeardAt = Clock;
    mgr.OnPeerMap(parts[6 + CHANNELS * 2]);
    i = int(parts[5 + CHANNELS * 2]);
    bLate = i < PeerPkt;
    PeerPkt = Max(PeerPkt, i);
    bOurs = int(parts[4]) == Epoch;
    if (bOurs)
    {
        HeardAt = Clock;
        for (c = 0; c < CHANNELS; c++)
            TakeAck(c, int(parts[5 + c * 2]), int(parts[6 + c * 2]));
    }
    else
    {
        bAckDue = true;    // tells the partner our epoch
        if (int(parts[4]) != 0)
            return;        // meant for the level we have left
    }

    n = 0;
    while (s != "" && n < LINES_MAX)
    {
        i = InStr(s, Chr(10));
        if (i < 0)
            i = Len(s);
        line = Left(s, i);
        s = Mid(s, i + 1);
        n++;
        // over the limit: not confirmed, so a reliable one comes again
        if (MsgTokens < 1.0 || MsgFrame >= MSG_FRAME)
        {
            CntDropped++;
            return;
        }
        MsgTokens -= 1.0;
        MsgFrame++;
        if (Left(line, 2) == "R|")
        {
            if (bOurs)
                TakeReliable(Mid(line, 2));
        }
        else if (line != "" && (!bLate || Left(line, 3) == "BYE") && Afford(line))
            mgr.OnMessage(line, false, bOurs);
        if (bDeleteMe || mgr == None || Left(line, 3) == "BYE")
            return;
    }
}

function TakeReliable(string s)
{
    local int c, num, i, slot;

    i = InStr(s, "|");
    if (i != 1)
        return;
    c = Asc(s) - 48;
    s = Mid(s, 2);
    i = InStr(s, "|");
    if (c < 0 || c >= CHANNELS || i < 1 || i > 9)
        return;
    num = int(Left(s, i));
    s = Mid(s, i + 1);
    bAckDue = true;    // also when we have it: the confirmation got lost
    if (num < WantNum[c] || num >= WantNum[c] + WINDOW || s == "")
        return;
    slot = c * WINDOW + num % WINDOW;
    HoldNum[slot] = num;
    HoldBody[slot] = s;
    Deliver(c);
}

// A costly message has to wait when the partner sends too many of them.
function bool Afford(string line)
{
    local int i;

    i = InStr(line, "|");
    if (i >= 0)
        line = Left(line, i);
    if (!mgr.IsCostly(line))
        return true;
    if (RareTokens < 1.0)
        return false;
    RareTokens -= 1.0;
    return true;
}

// Hands over what is next in a channel.
function Deliver(int c)
{
    local int i, slot;
    local string s;

    slot = c * WINDOW + WantNum[c] % WINDOW;
    while (HoldNum[slot] == WantNum[c])
    {
        s = HoldBody[slot];
        if (!Afford(s))
            return;
        HoldNum[slot] = 0;
        HoldBody[slot] = "";
        WantNum[c]++;
        i = Epoch;
        mgr.OnMessage(s, true, true);
        if (bDeleteMe || mgr == None || i != Epoch)
            return;
        slot = c * WINDOW + WantNum[c] % WINDOW;
    }
}

function string Stats()
{
    local string s;

    s = "pkts="$CntPkts$" chars="$CntChars$" resent="$CntResent$" waiting="$NumOut$" resync="$CntResync
        $" readmost="$CntReadMost$" readfull="$CntReadFull$" refused="$CntRefused$" dropped="$CntDropped;
    CntPkts = 0;
    CntChars = 0;
    CntReadMost = 0;
    return s;
}

event Destroyed()
{
    mgr = None;
    Super.Destroyed();
}

defaultproperties
{
    // keeps listening while the game is paused (the game pauses while
    // waiting for a partner who dropped out)
    bTickIgnoredWhenPaused=False
    bAlwaysTick=True
}
