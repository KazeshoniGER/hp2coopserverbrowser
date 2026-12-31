//================================================================================
// CoopExtBoard - the Quidditch board, read together.
//
// Who walks up to the board opens its page; the common pause then opens the same
// page for the partner instead of the ESC menu. Each sees the other's mouse
// (CoopExtPages) and what the other clicks. Either may start a match; a guest's click counts as
// agreed while the host reads the board, too.
//
// QB|1, QB|0      our board is open / closed
// QBC|match       we clicked this match (0..5)
//================================================================================

class CoopExtBoard extends Object;

const CLICK_SHOWN = 2.5;
const MARK = 3.0;             // the frame round a clicked match

var CoopManager Mgr;
var bool bOurs, bTheirs;
var float ClickLeft;
var int ClickMatch;

function Init(CoopManager m)
{
    Mgr = m;
}

function LinkReset()
{
    bOurs = false;
    bTheirs = false;
    ClickLeft = 0;
}

function FEBook Book()
{
    return CoopExtMain(Mgr.Ext).Session.Book();
}

// The board's page, opened at the board (from the ESC menu it only shows).
function bool Reading()
{
    local FEBook b;

    b = Book();
    return b != None && b.bIsOpen && b.curPage != None && b.curPage == b.QuidPage && b.prevPage != b.InGamePage;
}

// Every frame, before the common pause is asked for: the partner knows which
// page to open.
function Watch()
{
    local bool b;

    b = Mgr.bConnected && Mgr.RemoteMap == Mgr.MapName() && Reading();
    if (b == bOurs)
        return;
    bOurs = b;
    Mgr.SendPeer("QB|"$int(b));
}

function bool PeerMessage(out string parts[24], int n)
{
    if (parts[2] == "QB")
    {
        if (n < 4)
            return true;
        bTheirs = parts[3] == "1" && Mgr.RemoteMap == Mgr.MapName();
        ClickLeft = 0;
        return true;
    }
    if (parts[2] == "QBC")
    {
        if (n < 4 || !bTheirs || Mgr.Player == None || !Mgr.MayPeerSay())
            return true;
        ClickMatch = Clamp(int(parts[3]), 0, 5);
        ClickLeft = CLICK_SHOWN;
        Mgr.LogMsg("board: "$Mgr.RemoteName$" clicked match "$ClickMatch);
        if (bOurs && !Mgr.Player.quidGameResults[ClickMatch].bLocked)
            CoopExtMain(Mgr.Ext).Session.AgreeTo("Quidditch");
        return true;
    }
    return false;
}

function Click(FEQuidPage P, UWindowDialogControl C)
{
    local int i;

    if (!bOurs)
        return;
    for (i = 0; i < 6; i++)
        if (P.startGameButtons[i] == C)
            Mgr.SendPeer("QBC|"$i);
}

function Tick(FEQuidPage P, float dt)
{
    ClickLeft = FMax(0, ClickLeft - dt);
}

// Said beside their mouse: the match they clicked.
function string ClickNote()
{
    if (ClickLeft <= 0 || !bOurs)
        return "";
    return ": "$FEQuidPage(Book().QuidPage).matchLabel[ClickMatch].Text;
}

// The frame round the match they clicked.
function Paint(FEQuidPage P, Canvas C)
{
    local Color old;
    local HGameButton b;
    local Texture t;

    if (!bOurs || !bTheirs || ClickLeft <= 0)
        return;
    old = C.DrawColor;
    C.DrawColor.R = 255;
    C.DrawColor.G = 200;
    C.DrawColor.B = 60;
    b = P.startGameButtons[ClickMatch];
    t = Texture'UWindow.WhiteTexture';
    P.DrawStretchedTexture(C, b.WinLeft, b.WinTop, b.WinWidth, MARK, t);
    P.DrawStretchedTexture(C, b.WinLeft, b.WinTop + b.WinHeight - MARK, b.WinWidth, MARK, t);
    P.DrawStretchedTexture(C, b.WinLeft, b.WinTop, MARK, b.WinHeight, t);
    P.DrawStretchedTexture(C, b.WinLeft + b.WinWidth - MARK, b.WinTop, MARK, b.WinHeight, t);
    C.DrawColor = old;
}
