# UI

Planned contents (nothing exists yet): performer secret card and gesture help, observer guess panel with feedback,
round timer, reveal screen, round score summary. Re-uses the shared HUD (`ui/hud/`) and style (`ui/ui_style.gd`);
only panels that exist for this level alone live here.

Secrecy rule: a client only ever builds secret-card UI from data the host sent to that one player.
