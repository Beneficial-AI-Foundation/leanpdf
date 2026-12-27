#!/usr/bin/env python3
"""A drag source for the viewer smoke test (task 28.15): the source side of the XDND protocol,
through libX11 with ctypes (standard library only). Linux/X11.

  python3 -I SRC/TOOLS/xdnd-source.py CASE [URI-LIST-FILE [TIME]]

Finds the one window with the property XdndAware on $DISPLAY and drags over it. CASE:
  text    only text/plain is offered: prints the answer to XdndPosition, then leaves
  uris    text/uri-list among three types: drops the list of URI-LIST-FILE
  types   the same with five types, named by the property XdndTypeList
  gone    enters and drops, and closes its display at once (the target must survive that)
TIME is the time stamp of the drag, default 0. Toolkits send the time of the pointer event; lean-gtk
takes no drag with 0 (task 30.14a).
Prints `status N` (the accept bit of XdndStatus), `finished N` (the accept bit of XdndFinished) and
`asked TYPE` (what the target converted the selection to). Exit 1 when an answer does not come
within 10 s, 2 when no target is found.
"""
import ctypes as C
import ctypes.util
import signal
import sys

X = C.CDLL(ctypes.util.find_library("X11") or "libX11.so.6")
Atom = Window = Time = C.c_ulong
P = C.c_void_p


class ClientMessage(C.Structure):
    _fields_ = [("type", C.c_int), ("serial", C.c_ulong), ("send_event", C.c_int), ("display", P),
                ("window", Window), ("message_type", Atom), ("format", C.c_int), ("l", C.c_long * 5)]


class SelectionRequest(C.Structure):
    _fields_ = [("type", C.c_int), ("serial", C.c_ulong), ("send_event", C.c_int), ("display", P),
                ("owner", Window), ("requestor", Window), ("selection", Atom), ("target", Atom),
                ("property", Atom), ("time", Time)]


class Selection(C.Structure):
    _fields_ = [("type", C.c_int), ("serial", C.c_ulong), ("send_event", C.c_int), ("display", P),
                ("requestor", Window), ("selection", Atom), ("target", Atom), ("property", Atom),
                ("time", Time)]


class Event(C.Union):
    _fields_ = [("type", C.c_int), ("client", ClientMessage), ("request", SelectionRequest),
                ("selection", Selection), ("pad", C.c_long * 24)]


def proto(name, res, *args):
    f = getattr(X, name)
    f.restype, f.argtypes = res, args
    return f


OpenDisplay = proto("XOpenDisplay", P, C.c_char_p)
CloseDisplay = proto("XCloseDisplay", C.c_int, P)
RootWindow = proto("XDefaultRootWindow", Window, P)
InternAtom = proto("XInternAtom", Atom, P, C.c_char_p, C.c_int)
GetAtomName = proto("XGetAtomName", C.c_char_p, P, Atom)
SimpleWindow = proto("XCreateSimpleWindow", Window, P, Window, C.c_int, C.c_int, C.c_uint, C.c_uint,
                     C.c_uint, C.c_ulong, C.c_ulong)
QueryTree = proto("XQueryTree", C.c_int, P, Window, C.POINTER(Window), C.POINTER(Window),
                  C.POINTER(C.POINTER(Window)), C.POINTER(C.c_uint))
GetProperty = proto("XGetWindowProperty", C.c_int, P, Window, Atom, C.c_long, C.c_long, C.c_int, Atom,
                    C.POINTER(Atom), C.POINTER(C.c_int), C.POINTER(C.c_ulong), C.POINTER(C.c_ulong),
                    C.POINTER(P))
ChangeProperty = proto("XChangeProperty", C.c_int, P, Window, Atom, Atom, C.c_int, C.c_int, C.c_void_p,
                       C.c_int)
SetOwner = proto("XSetSelectionOwner", C.c_int, P, Atom, Window, Time)
SendEvent = proto("XSendEvent", C.c_int, P, Window, C.c_int, C.c_long, P)
NextEvent = proto("XNextEvent", C.c_int, P, P)
Sync = proto("XSync", C.c_int, P, C.c_int)
Free = proto("XFree", C.c_int, P)

CLIENT_MESSAGE, SELECTION_REQUEST, SELECTION_NOTIFY = 33, 30, 31
XA_ATOM = 4


def main() -> int:
    case = sys.argv[1]
    data = open(sys.argv[2], "rb").read() if len(sys.argv) > 2 else b""
    time = int(sys.argv[3]) if len(sys.argv) > 3 else 0
    d = OpenDisplay(None)
    if not d:
        print("no display")
        return 2
    atom = lambda name: InternAtom(d, name.encode(), 0)
    aware = atom("XdndAware")

    def version(w):
        typ, fmt, n, after, p = Atom(), C.c_int(), C.c_ulong(), C.c_ulong(), P()
        GetProperty(d, w, aware, 0, 1, 0, XA_ATOM, typ, fmt, n, after, p)
        if not p.value:
            return 0
        v = C.cast(p, C.POINTER(C.c_ulong))[0] if n.value else 0
        Free(p)
        return v

    def find(w):
        out = [w] if version(w) else []
        root, parent, kids, n = Window(), Window(), C.POINTER(Window)(), C.c_uint()
        if QueryTree(d, w, root, parent, kids, n) and n.value:
            ids = [kids[i] for i in range(n.value)]
            Free(kids)
            for k in ids:
                out += find(k)
        return out

    root = RootWindow(d)
    targets = find(root)
    if len(targets) != 1:
        print(f"{len(targets)} windows with XdndAware")
        return 2
    target = targets[0]
    print(f"version {version(target)}")
    me = SimpleWindow(d, root, 0, 0, 1, 1, 0, 0, 0)
    selection, uris, plain = atom("XdndSelection"), atom("text/uri-list"), atom("text/plain")

    def send(name, *l):
        e = Event()
        e.client.type, e.client.window, e.client.format = CLIENT_MESSAGE, target, 32
        e.client.message_type = atom(name)
        for i, v in enumerate((me,) + l):
            e.client.l[i] = v
        SendEvent(d, target, 0, 0, C.byref(e))
        Sync(d, 0)

    def wait(name):
        """Serves the selection until the client message `name` comes."""
        want = atom(name)
        while True:
            e = Event()
            NextEvent(d, C.byref(e))
            if e.type == SELECTION_REQUEST:
                r = e.request
                print("asked " + GetAtomName(d, r.target).decode())
                ChangeProperty(d, r.requestor, r.property, r.target, 8, 0, data, len(data))
                a = Event()
                a.selection.type, a.selection.requestor = SELECTION_NOTIFY, r.requestor
                a.selection.selection, a.selection.target = r.selection, r.target
                a.selection.property, a.selection.time = r.property, r.time
                SendEvent(d, r.requestor, 0, 0, C.byref(a))
                Sync(d, 0)
            elif e.type == CLIENT_MESSAGE and e.client.message_type == want:
                return e.client

    signal.signal(signal.SIGALRM, signal.SIG_DFL)  # ends a blocked XNextEvent
    signal.alarm(10)
    SetOwner(d, selection, me, 0)
    copy, v5 = atom("XdndActionCopy"), 5 << 24
    if case == "text":
        send("XdndEnter", v5, plain, 0, 0)
    elif case == "types":
        ts = [plain, atom("TEXT"), atom("STRING"), atom("UTF8_STRING"), uris]
        ChangeProperty(d, me, atom("XdndTypeList"), XA_ATOM, 32, 0, (C.c_ulong * 5)(*ts), 5)
        send("XdndEnter", v5 | 1, ts[0], ts[1], ts[2])
    else:
        send("XdndEnter", v5, plain, uris, 0)
    send("XdndPosition", 0, (100 << 16) | 100, time, copy)
    if case == "gone":
        send("XdndDrop", 0, time)
        CloseDisplay(d)
        print("gone")
        return 0
    s = wait("XdndStatus")
    print(f"status {s.l[1] & 1}{' copy' if s.l[4] == copy else ''}")
    if case == "text":
        send("XdndLeave", 0)
        return 0
    send("XdndDrop", 0, time)
    print(f"finished {wait('XdndFinished').l[1] & 1}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
