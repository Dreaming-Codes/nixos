var BRAVE_APP_ID = "brave-browser";

function isBrave(w) {
    return w.app_id === BRAVE_APP_ID;
}

function compareKeys(a, b) {
    for (var i = 0; i < a.length; i++) {
        if (a[i] < b[i])
            return -1;
        if (a[i] > b[i])
            return 1;
    }
    return 0;
}

// Tiled windows by column distance from `anchor`, ties to the left, then tile distance.
// Floating windows keep their input order after the tiled ones.
// An anchor of [0, 0] yields plain left-to-right, top-to-bottom order.
function sortedRows(group, anchor) {
    function key(w, i) {
        var pos = w.layout && w.layout.pos_in_scrolling_layout;
        if (!pos)
            return [1, 0, 0, 0, 0, i];
        return [0, Math.abs(pos[0] - anchor[0]), pos[0], Math.abs(pos[1] - anchor[1]), pos[1], i];
    }
    return group.map(function (w, i) {
        return { w: w, key: key(w, i) };
    }).sort(function (a, b) {
        return compareKeys(a.key, b.key);
    }).map(function (e) {
        return { kind: "window", id: e.w.id, title: e.w.title || "Untitled" };
    });
}

function menu(windows, workspaces, sourceId) {
    var brave = windows.filter(isBrave);
    function on(ws) {
        return brave.filter(function (w) {
            return w.workspace_id === ws.id;
        });
    }
    var current = workspaces.find(function (ws) {
        return ws.is_focused;
    });

    var rows = [{ kind: "new" }];

    if (current) {
        var anchorWindow = windows.find(function (w) {
            return w.id === sourceId && w.workspace_id === current.id;
        }) || windows.find(function (w) {
            return w.id === current.active_window_id;
        });
        var pos = anchorWindow && anchorWindow.layout && anchorWindow.layout.pos_in_scrolling_layout;
        rows = rows.concat(sortedRows(on(current), pos || [0, 0]));
    }
    var defaultIndex = rows.length > 1 ? 1 : 0;

    var currentOutput = current ? current.output || "" : "";
    var others = workspaces.filter(function (ws) {
        return ws !== current;
    }).sort(function (a, b) {
        return compareKeys([(a.output || "") !== currentOutput, a.output || "", a.idx], [(b.output || "") !== currentOutput, b.output || "", b.idx]);
    });
    var multiOutput = workspaces.some(function (ws) {
        return ws.output !== workspaces[0].output;
    });

    others.forEach(function (ws) {
        var group = on(ws);
        if (group.length === 0)
            return;
        var name = ws.name || String(ws.idx);
        rows.push({ kind: "header", label: multiOutput && ws.output ? name + " · " + ws.output : name });
        rows = rows.concat(sortedRows(group, [0, 0]));
    });

    var selectable = [];
    rows.forEach(function (row, i) {
        if (row.kind !== "header")
            selectable.push(i);
    });
    return { rows: rows, selectable: selectable, default: defaultIndex };
}
