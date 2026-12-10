-- Migrated from Ghostty (config.ghostty:3): option+backspace sent ESC DEL,
-- which is the alt+backspace key (delete the previous word in most shells).
rex.bind("alt+backspace", "pane.send_key", { key = "alt+backspace" })
