import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";

const order = vm.createContext({});
vm.runInContext(readFileSync(new URL("./order.js", import.meta.url), "utf8"), order);
// JSON round trip moves the result out of the vm realm so deepEqual compares plain values.
const menu = (...args) => JSON.parse(JSON.stringify(order.menu(...args)));

const win = (id, app_id, ws, pos) => ({
    id,
    title: `w${id}`,
    app_id,
    workspace_id: ws,
    is_focused: false,
    is_floating: pos === null,
    layout: { pos_in_scrolling_layout: pos },
});
const brave = (id, ws, pos) => win(id, "brave-browser", ws, pos);
const ws = (id, idx, output, focused, active) => ({
    id,
    idx,
    name: null,
    output,
    is_active: focused,
    is_focused: focused,
    active_window_id: active,
});

const label = (row) => (row.kind === "new" ? "new" : row.kind === "header" ? `[${row.label}]` : String(row.id));
const labels = (m) => m.rows.map(label);
const target = (m, selected) => label(m.rows[m.selectable[selected]]);

test("current workspace: nearest first, tie goes left, floating last", () => {
    const windows = [
        brave(1, 10, [1, 1]),
        brave(2, 10, [5, 1]),
        brave(3, 10, null),
        brave(4, 10, [2, 1]),
        win(5, "kitty", 10, [3, 1]),
        brave(6, 10, [4, 1]),
    ];
    const m = menu(windows, [ws(10, 1, "DP-1", true, null)], 5);
    assert.deepEqual(labels(m), ["new", "4", "6", "1", "2", "3"]);
    assert.equal(target(m, m.default), "4");
});

test("brave source is nearest and tile distance breaks column ties", () => {
    const windows = [brave(1, 10, [2, 1]), brave(2, 10, [2, 3]), brave(3, 10, [2, 2]), brave(4, 10, [1, 1])];
    assert.deepEqual(labels(menu(windows, [ws(10, 1, "DP-1", true, null)], 2)), ["new", "2", "3", "1", "4"]);
});

test("falls back to the active window when the source is elsewhere or none", () => {
    const windows = [brave(1, 10, [1, 1]), brave(2, 10, [3, 1]), brave(3, 10, [4, 1]), win(9, "kitty", 20, [1, 1])];
    const workspaces = [ws(10, 1, "DP-1", true, 3), ws(20, 2, "DP-1", false, 9)];
    const fromElsewhere = menu(windows, workspaces, 9);
    assert.deepEqual(labels(fromElsewhere), ["new", "3", "2", "1"]);
    assert.deepEqual(labels(menu(windows, workspaces, null)), labels(fromElsewhere));
});

test("other workspaces follow in output then idx order with headers", () => {
    const windows = [
        brave(1, 10, [1, 1]),
        brave(2, 30, [2, 1]),
        brave(3, 30, null),
        brave(4, 30, [1, 2]),
        brave(5, 20, [1, 1]),
        brave(6, 40, [1, 1]),
    ];
    const workspaces = [
        ws(40, 1, "HDMI-A-1", false, null),
        { ...ws(30, 3, "DP-1", false, null), name: "web" },
        ws(10, 1, "DP-1", true, null),
        ws(20, 2, "DP-1", false, null),
        ws(50, 4, "DP-1", false, null),
    ];
    assert.deepEqual(labels(menu(windows, workspaces, null)), [
        "new",
        "1",
        "[2 · DP-1]",
        "5",
        "[web · DP-1]",
        "4",
        "2",
        "3",
        "[1 · HDMI-A-1]",
        "6",
    ]);
});

test("single output headers omit the output", () => {
    const workspaces = [ws(10, 1, "DP-1", true, null), ws(20, 2, "DP-1", false, null)];
    assert.deepEqual(labels(menu([brave(1, 20, [1, 1])], workspaces, null)), ["new", "[2]", "1"]);
});

test("PWA windows are excluded", () => {
    const windows = [win(1, "brave-mjoklplbddabcmpepnokjaffbmgbkkgg-Default", 10, [1, 1]), brave(2, 10, [2, 1])];
    assert.deepEqual(labels(menu(windows, [ws(10, 1, "DP-1", true, null)], null)), ["new", "2"]);
});

test("default is New window without a current-workspace Brave window", () => {
    const workspaces = [ws(10, 1, "DP-1", true, null), ws(20, 2, "DP-1", false, null)];
    const m = menu([brave(1, 20, [1, 1])], workspaces, null);
    assert.equal(target(m, m.default), "new");
});

test("headers are not selectable", () => {
    const workspaces = [ws(10, 1, "DP-1", true, null), ws(20, 2, "DP-1", false, null)];
    const m = menu([brave(1, 20, [1, 1]), brave(2, 20, [2, 1])], workspaces, null);
    assert.deepEqual(
        m.selectable.map((_, i) => target(m, i)),
        ["new", "1", "2"],
    );
});
