-- kalimdor: the Disciple of Naralex goes on after the first ambush in the
-- Wailing Caverns.
--
-- His escort path (waypoint_path 3678) has point 13 on the very spot of
-- point 12, where his script (wailing_cavernsScripts.cpp) pauses him and
-- summons two Deviate Ravagers, and unpauses him once both are dead. If no
-- Ravager went for him - a group took them first, and he has no "can assist"
-- flag to join it - he never left point 12, and the leg on to point 13 had
-- no length: the waypoint mover sent the same empty leg every second and
-- never counted him arrived. Escorting, unpaused, out of combat, he stood
-- there for good, his point-13 emote and "Come. We must continue..." never
-- said (cluster, Lorey's second try, 2026-11-28). The first try got on only
-- because a Ravager hit him and moved him off the spot.
--
-- Point 13 moved half a yard towards point 14 (-98.0871, 229.519,
-- -91.0755); its wait, facing and script (367802) as they were.
--
-- It can run again.
UPDATE `waypoint_path` SET `PositionX` = -103.897, `PositionY` = 234.099, `PositionZ` = -91.606
WHERE `PathId` = 3678 AND `Point` = 13;
