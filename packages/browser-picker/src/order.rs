use niri_ipc::{Window, Workspace};

pub const BRAVE_APP_ID: &str = "brave-browser";

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Row {
    NewWindow,
    Header(String),
    Window { id: u64, title: String },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Target {
    NewWindow,
    Window(u64),
}

/// `selectable` holds the indices into `rows` that can be selected, in order.
/// `default` is a position in `selectable`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Menu {
    pub rows: Vec<Row>,
    pub selectable: Vec<usize>,
    pub default: usize,
}

impl Menu {
    pub fn target(&self, selected: usize) -> Target {
        match self.rows[self.selectable[selected]] {
            Row::Window { id, .. } => Target::Window(id),
            _ => Target::NewWindow,
        }
    }
}

pub fn menu(windows: &[Window], workspaces: &[Workspace], source: Option<u64>) -> Menu {
    let brave: Vec<&Window> = windows
        .iter()
        .filter(|w| w.app_id.as_deref() == Some(BRAVE_APP_ID))
        .collect();
    let on = |ws: &Workspace| -> Vec<&Window> {
        brave
            .iter()
            .copied()
            .filter(|w| w.workspace_id == Some(ws.id))
            .collect()
    };
    let current = workspaces.iter().find(|ws| ws.is_focused);

    let mut rows = vec![Row::NewWindow];

    if let Some(ws) = current {
        let anchor = source
            .and_then(|id| {
                windows
                    .iter()
                    .find(|w| w.id == id && w.workspace_id == Some(ws.id))
            })
            .or_else(|| windows.iter().find(|w| Some(w.id) == ws.active_window_id))
            .and_then(|w| w.layout.pos_in_scrolling_layout)
            .unwrap_or((0, 0));
        push_sorted(&mut rows, on(ws), anchor);
    }
    let default = if rows.len() > 1 { 1 } else { 0 };

    let current_output = current.and_then(|ws| ws.output.as_deref());
    let mut others: Vec<&Workspace> = workspaces
        .iter()
        .filter(|ws| Some(ws.id) != current.map(|c| c.id))
        .collect();
    others.sort_by_key(|ws| {
        (
            ws.output.as_deref() != current_output,
            ws.output.clone(),
            ws.idx,
        )
    });
    let multi_output = workspaces
        .iter()
        .any(|ws| ws.output != workspaces[0].output);

    for ws in others {
        let group = on(ws);
        if group.is_empty() {
            continue;
        }
        let name = ws.name.clone().unwrap_or_else(|| ws.idx.to_string());
        rows.push(Row::Header(match (&ws.output, multi_output) {
            (Some(output), true) => format!("{name} · {output}"),
            _ => name,
        }));
        push_sorted(&mut rows, group, (0, 0));
    }

    let selectable = rows
        .iter()
        .enumerate()
        .filter(|(_, row)| !matches!(row, Row::Header(_)))
        .map(|(i, _)| i)
        .collect();
    Menu {
        rows,
        selectable,
        default,
    }
}

/// Tiled windows by column distance from `anchor`, ties to the left, then tile distance.
/// Floating windows keep their niri order after the tiled ones.
/// An anchor of (0, 0) yields plain left-to-right, top-to-bottom order.
fn push_sorted(rows: &mut Vec<Row>, mut group: Vec<&Window>, anchor: (usize, usize)) {
    group.sort_by_key(|w| match w.layout.pos_in_scrolling_layout {
        Some((col, tile)) => (
            0,
            col.abs_diff(anchor.0),
            col,
            tile.abs_diff(anchor.1),
            tile,
        ),
        None => (1, 0, 0, 0, 0),
    });
    rows.extend(group.into_iter().map(|w| Row::Window {
        id: w.id,
        title: w.title.clone().unwrap_or_else(|| "Untitled".into()),
    }));
}

#[cfg(test)]
mod tests {
    use super::*;
    use niri_ipc::WindowLayout;

    fn win(id: u64, app_id: &str, ws: u64, pos: Option<(usize, usize)>) -> Window {
        Window {
            id,
            title: Some(format!("w{id}")),
            app_id: Some(app_id.into()),
            pid: None,
            workspace_id: Some(ws),
            is_focused: false,
            is_floating: pos.is_none(),
            is_urgent: false,
            layout: WindowLayout {
                pos_in_scrolling_layout: pos,
                tile_size: (0., 0.),
                window_size: (0, 0),
                tile_pos_in_workspace_view: None,
                window_offset_in_tile: (0., 0.),
            },
            focus_timestamp: None,
        }
    }

    fn brave(id: u64, ws: u64, pos: Option<(usize, usize)>) -> Window {
        win(id, BRAVE_APP_ID, ws, pos)
    }

    fn ws(id: u64, idx: u8, output: &str, focused: bool, active: Option<u64>) -> Workspace {
        Workspace {
            id,
            idx,
            name: None,
            output: Some(output.into()),
            is_urgent: false,
            is_active: focused,
            is_focused: focused,
            active_window_id: active,
        }
    }

    fn labels(m: &Menu) -> Vec<String> {
        m.rows
            .iter()
            .map(|r| match r {
                Row::NewWindow => "new".into(),
                Row::Header(h) => format!("[{h}]"),
                Row::Window { id, .. } => id.to_string(),
            })
            .collect()
    }

    fn default_target(m: &Menu) -> Target {
        m.target(m.default)
    }

    #[test]
    fn current_workspace_nearest_first_tie_goes_left_floating_last() {
        let windows = [
            brave(1, 10, Some((1, 1))),
            brave(2, 10, Some((5, 1))),
            brave(3, 10, None),
            brave(4, 10, Some((2, 1))),
            win(5, "kitty", 10, Some((3, 1))),
            brave(6, 10, Some((4, 1))),
        ];
        let m = menu(&windows, &[ws(10, 1, "DP-1", true, None)], Some(5));
        assert_eq!(labels(&m), ["new", "4", "6", "1", "2", "3"]);
        assert_eq!(default_target(&m), Target::Window(4));
    }

    #[test]
    fn brave_source_is_nearest_and_tile_distance_breaks_column_ties() {
        let windows = [
            brave(1, 10, Some((2, 1))),
            brave(2, 10, Some((2, 3))),
            brave(3, 10, Some((2, 2))),
            brave(4, 10, Some((1, 1))),
        ];
        let m = menu(&windows, &[ws(10, 1, "DP-1", true, None)], Some(2));
        assert_eq!(labels(&m), ["new", "2", "3", "1", "4"]);
    }

    #[test]
    fn falls_back_to_active_window_when_source_is_elsewhere_or_none() {
        let windows = [
            brave(1, 10, Some((1, 1))),
            brave(2, 10, Some((3, 1))),
            brave(3, 10, Some((4, 1))),
            win(9, "kitty", 20, Some((1, 1))),
        ];
        let workspaces = [
            ws(10, 1, "DP-1", true, Some(3)),
            ws(20, 2, "DP-1", false, Some(9)),
        ];
        let from_elsewhere = menu(&windows, &workspaces, Some(9));
        assert_eq!(labels(&from_elsewhere), ["new", "3", "2", "1"]);
        assert_eq!(
            labels(&menu(&windows, &workspaces, None)),
            labels(&from_elsewhere)
        );
    }

    #[test]
    fn other_workspaces_follow_in_output_then_idx_order_with_headers() {
        let windows = [
            brave(1, 10, Some((1, 1))),
            brave(2, 30, Some((2, 1))),
            brave(3, 30, None),
            brave(4, 30, Some((1, 2))),
            brave(5, 20, Some((1, 1))),
            brave(6, 40, Some((1, 1))),
        ];
        let mut named = ws(30, 3, "DP-1", false, None);
        named.name = Some("web".into());
        let workspaces = [
            ws(40, 1, "HDMI-A-1", false, None),
            named,
            ws(10, 1, "DP-1", true, None),
            ws(20, 2, "DP-1", false, None),
            ws(50, 4, "DP-1", false, None),
        ];
        let m = menu(&windows, &workspaces, None);
        assert_eq!(
            labels(&m),
            [
                "new",
                "1",
                "[2 · DP-1]",
                "5",
                "[web · DP-1]",
                "4",
                "2",
                "3",
                "[1 · HDMI-A-1]",
                "6"
            ]
        );
    }

    #[test]
    fn single_output_headers_omit_output() {
        let windows = [brave(1, 20, Some((1, 1)))];
        let workspaces = [
            ws(10, 1, "DP-1", true, None),
            ws(20, 2, "DP-1", false, None),
        ];
        assert_eq!(
            labels(&menu(&windows, &workspaces, None)),
            ["new", "[2]", "1"]
        );
    }

    #[test]
    fn pwa_windows_are_excluded() {
        let windows = [
            win(
                1,
                "brave-mjoklplbddabcmpepnokjaffbmgbkkgg-Default",
                10,
                Some((1, 1)),
            ),
            brave(2, 10, Some((2, 1))),
        ];
        let m = menu(&windows, &[ws(10, 1, "DP-1", true, None)], None);
        assert_eq!(labels(&m), ["new", "2"]);
    }

    #[test]
    fn default_is_new_window_without_a_current_workspace_brave_window() {
        let windows = [brave(1, 20, Some((1, 1)))];
        let workspaces = [
            ws(10, 1, "DP-1", true, None),
            ws(20, 2, "DP-1", false, None),
        ];
        let m = menu(&windows, &workspaces, None);
        assert_eq!(default_target(&m), Target::NewWindow);
    }

    #[test]
    fn headers_are_not_selectable() {
        let windows = [brave(1, 20, Some((1, 1))), brave(2, 20, Some((2, 1)))];
        let workspaces = [
            ws(10, 1, "DP-1", true, None),
            ws(20, 2, "DP-1", false, None),
        ];
        let m = menu(&windows, &workspaces, None);
        let targets: Vec<Target> = (0..m.selectable.len()).map(|i| m.target(i)).collect();
        assert_eq!(
            targets,
            [Target::NewWindow, Target::Window(1), Target::Window(2)]
        );
    }
}
