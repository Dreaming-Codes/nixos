use std::io;

use niri_ipc::socket::Socket;
use niri_ipc::{Action, Request, Response, Window, Workspace, WorkspaceReferenceArg};

pub struct State {
    pub windows: Vec<Window>,
    pub workspaces: Vec<Workspace>,
    pub focused: Option<u64>,
    pub focused_workspace: Option<u64>,
}

fn send(request: Request) -> io::Result<Response> {
    Socket::connect()?.send(request)?.map_err(io::Error::other)
}

fn unexpected(response: Response) -> io::Error {
    io::Error::other(format!("unexpected niri response: {response:?}"))
}

pub fn windows() -> io::Result<Vec<Window>> {
    match send(Request::Windows)? {
        Response::Windows(windows) => Ok(windows),
        other => Err(unexpected(other)),
    }
}

pub fn state() -> io::Result<State> {
    let windows = windows()?;
    let workspaces = match send(Request::Workspaces)? {
        Response::Workspaces(workspaces) => workspaces,
        other => return Err(unexpected(other)),
    };
    let focused = windows.iter().find(|w| w.is_focused).map(|w| w.id);
    let focused_workspace = workspaces.iter().find(|ws| ws.is_focused).map(|ws| ws.id);
    Ok(State {
        windows,
        workspaces,
        focused,
        focused_workspace,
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

pub fn focus_workspace(id: u64) -> io::Result<()> {
    send(Request::Action(Action::FocusWorkspace {
        reference: WorkspaceReferenceArg::Id(id),
    }))
    .map(drop)
}
