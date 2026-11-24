mod niri;
mod order;

use std::cell::Cell;
use std::collections::HashSet;
use std::os::unix::process::CommandExt;
use std::process::{Command, Stdio};
use std::rc::Rc;
use std::thread::sleep;
use std::time::{Duration, Instant};

use gpui::{
    App, Bounds, Context, FocusHandle, KeyBinding, ScrollHandle, Size, Window,
    WindowBackgroundAppearance, WindowBounds, WindowKind, WindowOptions, actions, div,
    layer_shell::*, point, prelude::*, px, rgb,
};
use gpui_platform::application;

use order::{Menu, Row, Target};

/// Chromium opens new tabs in the window it last saw activated; give it time to notice.
const SETTLE_DELAY: Duration = Duration::from_millis(100);
const FOCUS_TIMEOUT: Duration = Duration::from_millis(500);
/// Long enough for a cold Brave start to map its first window.
const NEW_WINDOW_TIMEOUT: Duration = Duration::from_secs(10);
const POLL: Duration = Duration::from_millis(50);

const WIDTH: f32 = 480.;
const MAX_HEIGHT: f32 = 420.;
const URL_HEIGHT: f32 = 34.;
const ROW_HEIGHT: f32 = 30.;
const HEADER_HEIGHT: f32 = 24.;
const PADDING: f32 = 6.;

actions!(picker, [Up, Down, Confirm, Cancel]);

/// Where the link was opened from; `NewWindow` and cancel return here.
#[derive(Clone, Copy)]
struct Origin {
    window: Option<u64>,
    workspace: Option<u64>,
}

fn focus_for(target: Target, origin: Origin) {
    let _ = match (target, origin) {
        (Target::Window(id), _)
        | (
            Target::NewWindow,
            Origin {
                window: Some(id), ..
            },
        ) => niri::focus(id),
        (
            Target::NewWindow,
            Origin {
                workspace: Some(id),
                ..
            },
        ) => niri::focus_workspace(id),
        (Target::NewWindow, _) => Ok(()),
    };
}

fn brave(args: &[&str]) -> Command {
    let mut cmd = Command::new("brave");
    cmd.args(args);
    cmd
}

fn brave_ids() -> HashSet<u64> {
    niri::windows()
        .unwrap_or_default()
        .into_iter()
        .filter(|w| w.app_id.as_deref() == Some(order::BRAVE_APP_ID))
        .map(|w| w.id)
        .collect()
}

fn spawn(mut cmd: Command) {
    let _ = cmd
        .process_group(0)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();
}

fn launch(url: &str, target: Target) {
    match target {
        Target::NewWindow => {
            let before = brave_ids();
            spawn(brave(&["--new-window", url]));
            let deadline = Instant::now() + NEW_WINDOW_TIMEOUT;
            while Instant::now() < deadline {
                if let Some(&id) = brave_ids().difference(&before).next() {
                    let _ = niri::focus(id);
                    return;
                }
                sleep(POLL);
            }
        }
        Target::Window(id) => {
            let deadline = Instant::now() + FOCUS_TIMEOUT;
            while niri::focused_window().ok().flatten() != Some(id) && Instant::now() < deadline {
                sleep(Duration::from_millis(10));
            }
            sleep(SETTLE_DELAY);
            spawn(brave(&[url]));
        }
    }
}

struct Picker {
    menu: Menu,
    selected: usize,
    origin: Origin,
    url: String,
    outcome: Rc<Cell<Option<Target>>>,
    focus: FocusHandle,
    scroll: ScrollHandle,
}

impl Picker {
    fn select(&mut self, selected: usize, cx: &mut Context<Self>) {
        let selected = selected.min(self.menu.selectable.len() - 1);
        if selected == self.selected {
            return;
        }
        self.selected = selected;
        focus_for(self.menu.target(selected), self.origin);
        self.scroll.scroll_to_item(self.menu.selectable[selected]);
        cx.notify();
    }

    fn confirm(&mut self, window: &mut Window) {
        self.outcome.set(Some(self.menu.target(self.selected)));
        window.remove_window();
    }

    fn row(&self, ix: usize, row: &Row, cx: &mut Context<Self>) -> gpui::AnyElement {
        let label = match row {
            Row::Header(name) => {
                return div()
                    .h(px(HEADER_HEIGHT))
                    .px_3()
                    .pt_2()
                    .text_xs()
                    .text_color(rgb(0x7f8590))
                    .child(name.clone())
                    .into_any_element();
            }
            Row::NewWindow => "New window".to_string(),
            Row::Window { title, .. } => title.clone(),
        };
        let sel = self.menu.selectable.iter().position(|&r| r == ix).unwrap();
        let selected = sel == self.selected;
        div()
            .id(ix)
            .h(px(ROW_HEIGHT))
            .px_3()
            .flex()
            .items_center()
            .rounded_md()
            .text_sm()
            .when(matches!(row, Row::NewWindow), |d| {
                d.text_color(rgb(0x9ecbff))
            })
            .when(selected, |d| d.bg(rgb(0x2f3542)))
            .child(div().truncate().child(label))
            .on_mouse_move(cx.listener(move |this, _, _, cx| this.select(sel, cx)))
            .on_click(cx.listener(move |this, _, window, cx| {
                this.select(sel, cx);
                this.confirm(window);
            }))
            .into_any_element()
    }
}

impl Render for Picker {
    fn render(&mut self, _window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let rows: Vec<_> = self
            .menu
            .rows
            .iter()
            .enumerate()
            .map(|(ix, row)| self.row(ix, row, cx))
            .collect();
        div()
            .track_focus(&self.focus)
            .on_action(
                cx.listener(|this, _: &Up, _, cx| this.select(this.selected.saturating_sub(1), cx)),
            )
            .on_action(cx.listener(|this, _: &Down, _, cx| this.select(this.selected + 1, cx)))
            .on_action(cx.listener(|this, _: &Confirm, window, _| this.confirm(window)))
            .on_action(cx.listener(|_, _: &Cancel, window, _| window.remove_window()))
            .size_full()
            .flex()
            .flex_col()
            .bg(rgb(0x1b1e24))
            .border_1()
            .border_color(rgb(0x343a46))
            .rounded_xl()
            .overflow_hidden()
            .text_color(rgb(0xd8dee9))
            .child(
                div()
                    .h(px(URL_HEIGHT))
                    .flex_none()
                    .px_3()
                    .flex()
                    .items_center()
                    .border_b_1()
                    .border_color(rgb(0x2a2f39))
                    .text_xs()
                    .text_color(rgb(0x8b93a1))
                    .child(div().truncate().child(self.url.clone())),
            )
            .child(
                div()
                    .id("rows")
                    .flex_1()
                    .p(px(PADDING))
                    .overflow_y_scroll()
                    .track_scroll(&self.scroll)
                    .children(rows),
            )
    }
}

fn height(menu: &Menu) -> f32 {
    let rows: f32 = menu
        .rows
        .iter()
        .map(|r| match r {
            Row::Header(_) => HEADER_HEIGHT,
            _ => ROW_HEIGHT,
        })
        .sum();
    (URL_HEIGHT + rows + 2. * PADDING + 2.).min(MAX_HEIGHT)
}

fn open_plain(url: &str) -> ! {
    let err = brave(&[url]).exec();
    eprintln!("browser-picker: failed to exec brave: {err}");
    std::process::exit(1);
}

fn main() {
    let Some(url) = std::env::args().nth(1) else {
        eprintln!("usage: browser-picker <url>");
        std::process::exit(2);
    };
    let Ok(state) = niri::state() else {
        open_plain(&url);
    };
    let menu = order::menu(&state.windows, &state.workspaces, state.focused);
    if menu.selectable.len() == 1 {
        launch(&url, Target::NewWindow);
        return;
    }
    let source = state.focused;
    let origin = Origin {
        window: source,
        workspace: state.focused_workspace,
    };
    let outcome = Rc::new(Cell::new(None));

    let picker_outcome = outcome.clone();
    let picker_url = url.clone();
    let url_for_fallback = url.clone();
    application().run(move |cx: &mut App| {
        cx.bind_keys([
            KeyBinding::new("up", Up, None),
            KeyBinding::new("ctrl-p", Up, None),
            KeyBinding::new("shift-tab", Up, None),
            KeyBinding::new("down", Down, None),
            KeyBinding::new("ctrl-n", Down, None),
            KeyBinding::new("tab", Down, None),
            KeyBinding::new("enter", Confirm, None),
            KeyBinding::new("escape", Cancel, None),
        ]);
        let size = Size::new(px(WIDTH), px(height(&menu)));
        let opened = cx.open_window(
            WindowOptions {
                titlebar: None,
                window_bounds: Some(WindowBounds::Windowed(Bounds {
                    origin: point(px(0.), px(0.)),
                    size,
                })),
                app_id: Some("browser-picker".into()),
                window_background: WindowBackgroundAppearance::Transparent,
                kind: WindowKind::LayerShell(LayerShellOptions {
                    namespace: "browser-picker".into(),
                    layer: Layer::Overlay,
                    keyboard_interactivity: KeyboardInteractivity::Exclusive,
                    ..Default::default()
                }),
                ..Default::default()
            },
            |window, cx| {
                cx.new(|cx| {
                    let focus = cx.focus_handle();
                    window.focus(&focus, cx);
                    cx.observe_window_activation(window, |_, window, _| {
                        if !window.is_window_active() {
                            window.remove_window();
                        }
                    })
                    .detach();
                    let selected = menu.default;
                    focus_for(menu.target(selected), origin);
                    Picker {
                        menu,
                        selected,
                        origin,
                        url: picker_url,
                        outcome: picker_outcome,
                        focus,
                        scroll: ScrollHandle::new(),
                    }
                })
            },
        );
        if let Err(err) = opened {
            eprintln!("browser-picker: failed to open window: {err:#}");
            open_plain(&url_for_fallback);
        }
    });

    match outcome.get() {
        Some(target) => {
            focus_for(target, origin);
            launch(&url, target);
        }
        None => focus_for(Target::NewWindow, origin),
    }
}
