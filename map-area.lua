--[[--
	Quest areas on the world map.
	For every quest on the current map the objective coordinates are clustered and each
	cluster is drawn as a filled polygon with a numbered badge (position in the quest log).
	Hovering shows the objectives, clicking the badge opens the quest in the quest log.
	Geometry lives in map-area-geometry.lua.
--]]--
local __addon, __private = ...;
local MT = __private.MT;
local CT = __private.CT;
local VT = __private.VT;
local DT = __private.DT;

-->		upvalue
	local next = next;
	local max, floor = math.max, math.floor;
	local CreateFrame = CreateFrame;
	local WorldMapFrame = WorldMapFrame;
	local GameTooltip = GameTooltip;
	local GetQuestLogIndexByID = GetQuestLogIndexByID;
	local ShowUIPanel = ShowUIPanel;
	local _G = _G;

-->
	local mapCanvas = WorldMapFrame:GetCanvas();
	local __MAIN_META = VT.MAIN_META;
	local BADGE_FONT = GameFontNormal:GetFont();

-->
MT.BuildEnv("map-area");
-->		constant
	local CLUSTER_DIST = 8.0;			--	map-% units: points chained closer than this share one area
	local AREA_PAD = 1.5;				--	map-% units: how far an area extends beyond its points
	local FILL_R, FILL_G, FILL_B, FILL_A = 0.55, 0.50, 1.00, 0.60;
	local IDLE_ALPHA, HOVER_ALPHA = 0.6, 1.0;	--	multiplies the fill; hover brightens
	local BADGE_BASE_SIZE = 22;
	local BADGE_TEXTURE = [[Interface\AddOns\]] .. __addon .. [[\libs\ala\Media\Texture\Circle]];
	local COMMON_TAG, LARGE_TAG = -9998, -9999;	--	uuid ref textures, see main.lua uuid comment
	local BADGE_LEVEL_OFS = 12;				--	above the varied pins (wm_wrap level + 0..10)
-->
	local wrap = CreateFrame('FRAME', nil, VT.MAP_WM_WRAP);
	wrap:SetSize(1, 1);
	wrap:SetPoint("CENTER");
	local areas_inuse = {  };
	local areas_unused = {  };
	local badge_size = BADGE_BASE_SIZE;
	local timer_armed = false;
	local stale = false;
	-->		function predef
		local Area_OnEnter, Area_OnLeave, Area_OnMouseWheel, Badge_OnEnter, Badge_OnLeave, Badge_OnClick;
	-->		--	tooltip / click
		local function SetQuestTooltip(owner, quest, anchor)
			local qmeta = __MAIN_META[quest];
			if qmeta == nil then
				return;
			end
			GameTooltip:SetOwner(owner, anchor);
			GameTooltip:AddLine(qmeta.title or ("Quest: " .. quest), 1.0, 0.82, 0.0);
			for line = 1, qmeta.num_lines or 0 do
				local meta_line = qmeta[line];
				if meta_line ~= nil and meta_line[4] ~= nil then
					if meta_line[5] then
						GameTooltip:AddLine("- " .. meta_line[4], 0.5, 1.0, 0.5);
					else
						GameTooltip:AddLine("- " .. meta_line[4], 1.0, 1.0, 1.0);
					end
				end
			end
			GameTooltip:Show();
		end
		function Area_OnEnter(self)
			self.fill:SetAlpha(HOVER_ALPHA);
			SetQuestTooltip(self, self.quest, "ANCHOR_CURSOR");
		end
		function Area_OnLeave(self)
			self.fill:SetAlpha(IDLE_ALPHA);
			MT.OnLeave(self);
		end
		function Area_OnMouseWheel(self, delta)	--	zoom keeps working over an area
			local container = WorldMapFrame.ScrollContainer;
			if container ~= nil and container.OnMouseWheel ~= nil then
				container:OnMouseWheel(delta);
			end
		end
		function Badge_OnEnter(self)
			local area = self:GetParent();
			area.fill:SetAlpha(HOVER_ALPHA);
			SetQuestTooltip(self, area.quest, "ANCHOR_RIGHT");
		end
		function Badge_OnLeave(self)
			self:GetParent().fill:SetAlpha(IDLE_ALPHA);
			MT.OnLeave(self);
		end
		function Badge_OnClick(self)
			local index = GetQuestLogIndexByID(self:GetParent().quest);
			if index ~= nil and index > 0 then
				ShowUIPanel(QuestLogFrame);
				QuestLog_SetSelection(index);		--	expands a collapsed header itself
			end
		end
	-->		--	frames
		local function NewArea()
			local area = next(areas_unused);
			if area == nil then
				area = CreateFrame('FRAME', nil, wrap);
				area:EnableMouse(true);
				if area.SetPropagateMouseClicks ~= nil then
					area:SetPropagateMouseClicks(true);	--	map dragging and zone clicks keep working through the area
				end
				area:SetScript("OnEnter", Area_OnEnter);
				area:SetScript("OnLeave", Area_OnLeave);
				area:EnableMouseWheel(true);
				area:SetScript("OnMouseWheel", Area_OnMouseWheel);
				local fill = CreateFrame('FRAME', nil, area);
				fill:SetAllPoints();
				area.fill = fill;
				area.tris = {  };
				area.num_tris = 0;
				local badge = CreateFrame('BUTTON', nil, area);
				badge:SetScript("OnEnter", Badge_OnEnter);
				badge:SetScript("OnLeave", Badge_OnLeave);
				badge:SetScript("OnClick", Badge_OnClick);
				local bg = badge:CreateTexture(nil, "BACKGROUND");
				bg:SetAllPoints();
				bg:SetTexture(BADGE_TEXTURE);
				bg:SetVertexColor(0.10, 0.10, 0.10, 0.90);
				local text = badge:CreateFontString(nil, "OVERLAY", "GameFontNormal");
				text:SetPoint("CENTER");
				badge.text = text;
				area.badge = badge;
			else
				areas_unused[area] = nil;
			end
			areas_inuse[area] = 1;
			return area;
		end
		local function ReleaseArea(area)
			areas_inuse[area] = nil;
			areas_unused[area] = 1;
			area.quest = nil;
			for index = 1, area.num_tris do
				area.tris[index]:Hide();
			end
			area.num_tris = 0;
			area:Hide();
		end
		local function ReleaseAll()
			for area, _ in next, areas_inuse do
				ReleaseArea(area);
			end
		end
		--	local coords in canvas pixels, y growing downward
		local function SetTriangle(area, index, ax, ay, bx, by, cx, cy)
			local tex = area.tris[index];
			if tex == nil then
				tex = area.fill:CreateTexture(nil, "ARTWORK");
				tex:SetColorTexture(FILL_R, FILL_G, FILL_B, FILL_A);
				tex:SetPoint("TOPLEFT", area.fill, "TOPLEFT", 0, 0);
				tex:SetSize(1, 1);
				area.tris[index] = tex;
			end
			--	a 1x1 quad whose corners are moved onto the triangle; corners 3 and 4 coincide so one half collapses
			tex:SetVertexOffset(1, ax, -ay);			--	upper-left,  natural (0, 0)
			tex:SetVertexOffset(2, bx, 1 - by);		--	lower-left,  natural (0, -1)
			tex:SetVertexOffset(3, cx - 1, -cy);		--	upper-right, natural (1, 0)
			tex:SetVertexOffset(4, cx - 1, 1 - cy);	--	lower-right, natural (1, -1)
			tex:Show();
		end
		local function SetBadgeSize(badge)
			badge:SetSize(badge_size, badge_size);
			badge.text:SetFont(BADGE_FONT, floor(badge_size * 0.55 + 0.5), "OUTLINE");
		end
		--	hull vertices and centroid in map-% units; sx, sy convert to canvas pixels
		local function DrawArea(quest, ordinal, hull, cx, cy, sx, sy, level)
			local minx, miny, maxx, maxy = hull[1][1], hull[1][2], hull[1][1], hull[1][2];
			for index = 2, #hull do
				local v = hull[index];
				if v[1] < minx then minx = v[1]; end
				if v[2] < miny then miny = v[2]; end
				if v[1] > maxx then maxx = v[1]; end
				if v[2] > maxy then maxy = v[2]; end
			end
			local area = NewArea();
			area.quest = quest;
			area:SetFrameLevel(level);
			area.fill:SetFrameLevel(level);
			area.badge:SetFrameLevel(level + BADGE_LEVEL_OFS);
			area:ClearAllPoints();
			area:SetPoint("TOPLEFT", mapCanvas, "TOPLEFT", minx * sx, -miny * sy);
			area:SetSize(max((maxx - minx) * sx, 1), max((maxy - miny) * sy, 1));
			local ox, oy = (cx - minx) * sx, (cy - miny) * sy;
			local num = #hull;
			for index = 1, num do
				local a, b = hull[index], hull[index % num + 1];
				SetTriangle(area, index, ox, oy, (a[1] - minx) * sx, (a[2] - miny) * sy, (b[1] - minx) * sx, (b[2] - miny) * sy);
			end
			area.num_tris = num;
			area.fill:SetAlpha(IDLE_ALPHA);
			local badge = area.badge;
			badge:ClearAllPoints();
			badge:SetPoint("CENTER", area, "TOPLEFT", ox, -oy);
			SetBadgeSize(badge);
			badge.text:SetText(ordinal ~= nil and ordinal or "?");
			area:Show();
		end
	-->		--	data
		--	[quest] = { coord, ... } for every quest with an unfinished objective drawn on this map
		local function CollectQuestPoints(map)
			local byQuest = {  };
			local tblocked, pblocked = VT.QUEST_TEMPORARILY_BLOCKED, VT.QUEST_PREMANENTLY_BLOCKED;
			for layer = 1, 2 do
				local meta = VT.MAP_META[layer][map];
				if meta ~= nil then
					local tag = layer == 1 and COMMON_TAG or LARGE_TAG;
					for uuid, data in next, meta do
						local coords = data[1];
						if #coords > 0 then
							for quest, refs in next, uuid[4] do
								local qmeta = __MAIN_META[quest];
								if qmeta ~= nil and tblocked[quest] ~= true and pblocked[quest] ~= true then
									local active = false;
									for line, texture in next, refs do
										if line == 'extra' then
											active = true;
											break;
										end
										local meta_line = qmeta[line];
										if meta_line ~= nil and not meta_line[5] and texture == tag then
											active = true;
											break;
										end
									end
									if active then
										local points = byQuest[quest];
										if points == nil then
											points = {  };
											byQuest[quest] = points;
										end
										for index = 1, #coords do
											points[#points + 1] = coords[index];
										end
									end
								end
							end
						end
					end
				end
			end
			return byQuest;
		end
		local function Rebuild()
			timer_armed = false;
			if not WorldMapFrame:IsShown() then
				stale = true;
				return;
			end
			stale = false;
			ReleaseAll();
			if not VT.SETTING.worldmap_quest_area then
				return;
			end
			local map = WorldMapFrame:GetMapID();
			if map == nil or (not VT.SETTING.show_in_continent and CT.ContinentMapID[map] ~= nil) then
				return;
			end
			local W, H = mapCanvas:GetWidth(), mapCanvas:GetHeight();
			if W <= 0 or H <= 0 then
				return;
			end
			local sx, sy = W * 0.01, H * 0.01;
			local level = max(VT.MAP_WM_WRAP:GetFrameLevel() - 1, 0);	--	fills stay under every pin
			wrap:SetFrameLevel(level);
			local byQuest = CollectQuestPoints(map);
			for quest, points in next, byQuest do
				local ordinal = __MAIN_META[quest].ordinal;
				local clusters = MT.AreaCluster(points, CLUSTER_DIST);
				for index = 1, #clusters do
					local cluster = clusters[index];
					local hull = MT.AreaPaddedHull(cluster, AREA_PAD);
					if #hull >= 3 then
						local cx, cy = MT.AreaCentroid(cluster);
						DrawArea(quest, ordinal, hull, cx, cy, sx, sy, level);
					end
				end
			end
		end
	-->		--	extern method
		--	coalesces every node/map change into one rebuild
		function MT.MapAreaMarkDirty()
			if not timer_armed then
				timer_armed = true;
				MT._TimerStart(Rebuild, 0.1, 1);
			end
		end
		function MT.MapAreaOnShow()
			if stale then
				MT.MapAreaMarkDirty();
			end
		end
		--	badges keep a readable size when the canvas zooms, like the pins
		function MT.MapAreaSetCanvasScale(scale)
			badge_size = BADGE_BASE_SIZE;
			local worldmap_pin_scale_max = VT.SETTING.worldmap_pin_scale_max;
			if scale > worldmap_pin_scale_max then
				badge_size = badge_size * worldmap_pin_scale_max / scale;
			end
			for area, _ in next, areas_inuse do
				SetBadgeSize(area.badge);
			end
		end
--
