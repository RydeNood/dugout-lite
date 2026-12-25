local world_path = "C:\\Projects\\FC26_Career_Suite\\world_evolution\\fc26_world_evolution.lua"
local story_path = "C:\\Projects\\FC26_Career_Suite\\story_engine\\fc26_story_bridge.lua"

local ok_w, err_w = pcall(dofile, world_path)
if not ok_w then MessageBox("WorldEvo v5.1.11 Load Error", tostring(err_w)); return end

local ok_s, err_s = pcall(dofile, story_path)
if not ok_s then MessageBox("StoryBridge v5.1.8 Load Error", tostring(err_s)); return end

_G.FC26_StoryBridge_ExportNow()
_G.FC26_WorldEvo_ManualSync()