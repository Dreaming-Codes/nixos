use std::io;

use niri_ipc::socket::Socket;
use niri_ipc::{Action, Request, Response, Window, Workspace};

pub struct State {
    pub windows: Vec<Window>,
    pub workspaces: Vec<Workspace>,
    pub focused: Option<u64>,
}

fn send(request: Request) -> io::Result<Response> {
    Socket::connect()?.send(request)?.map_err(io::Error::other)
}

fn unexpected(response: Response) -> io::Error {
    io::Error::other(format!("unexpected niri response: {response:?}"))
}

pub fn state() -> io::Result<State> {
    let windows = match send(Request::Windows)? {
        Response::Windows(windows) => windows,
        other => return Err(unexpected(other)),
    };
    let workspaces = match send(Request::Workspaces)? {
        Response::Workspaces(workspaces) => workspaces,
        other => return Err(unexpected(other)),
    };
    let focused = windows.iter().find(|w| w.is_focused).map(|w| w.id);
    Ok(State {
        windows,
        workspaces,
        focused,
    })
}

pub fn focused_window() -> io::Result<Option<u64>> {
    match send(Request::FocusedWindow)? {
        Response::FocusedWindow(window) => Ok(window.map(|w| w.id)),
        other => Err(unexpected(other)),
    }
}

pub fn focus(id: u64) -> io::Result<()> {
    send(Request::Action(Action::FocusWindow { id })).map(drop)
}
