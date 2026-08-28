--[[--
	Quest areas on the world map.
	For every quest on the current map the objective coordinates are clustered; each
	cluster gets a numbered badge (position in the quest log) and one padded convex hull
	per mob or object type.  Everything is always visible; hovering a badge focuses that
	quest (its shapes at full strength and in front, the others dimmed) and shows a
	tooltip beside the cursor.  Clicking a badge opens the quest in the quest log.
	Geometry lives in map-area-geometry.lua.
--]]--
local __addon, __private = ...;
local MT = __private.MT;
local CT = __private.CT;
local VT = __private.VT;
local DT = __private.DT;

-->		upvalue
	local next = next;
	local max, floor, sqrt, huge = math.max, math.floor, math.sqrt, math.huge;
	local tsort = table.sort;
	local CreateFrame = CreateFrame;
	local WorldMapFrame = WorldMapFrame;
	local GameTooltip = GameTooltip;
	local UIParent = UIParent;
	local GetCursorPosition = GetCursorPosition;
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
	local FILL_ALPHA, OUTLINE_ALPHA = 0.50, 0.95;
	local IDLE_ALPHA, FOCUS_ALPHA, DIM_ALPHA = 0.6, 1.0, 0.15;	--	shape alpha: resting, hovered quest, other quests
	local OUTLINE_WIDTH = 2.0;			--	canvas pixels at normal zoom
	local PALETTE = {					--	one colour per quest, keyed by its position in the quest log
		{ 0.55, 0.50, 1.00, },	--	violet
		{ 1.00, 0.55, 0.20, },	--	orange
		{ 0.20, 0.85, 0.95, },	--	cyan
		{ 1.00, 0.35, 0.60, },	--	pink
		{ 0.45, 0.95, 0.35, },	--	green
		{ 1.00, 0.90, 0.20, },	--	yellow
		{ 0.30, 0.55, 1.00, },	--	blue
		{ 1.00, 0.35, 0.30, },	--	red
	};
	local BADGE_BASE_SIZE = 22;
	local BADGE_GAP = 2;				--	badges closer than size + gap are pushed apart
	local BADGE_GLOW_SCALE = 2.2;
	local BADGE_TEXTURE = [[Interface\AddOns\]] .. __addon .. [[\libs\ala\Media\Texture\Circle]];
	local BADGE_GLOW_TEXTURE = [[Interface\AddOns\]] .. __addon .. [[\libs\ala\Media\Texture\HLCircle]];
	local TOOLTIP_OFFSET_X = 16;		--	tooltip sits right of the cursor, like retail
	local COMMON_TAG, LARGE_TAG = -9998, -9999;	--	uuid ref textures, see main.lua uuid comment
	local BADGE_LEVEL_OFS = 12;				--	above the varied pins (wm_wrap level + 0..10)
-->
	local wrap = CreateFrame('FRAME', nil, VT.MAP_WM_WRAP);
	wrap:SetSize(1, 1);
	wrap:SetPoint("CENTER");
	local areas_inuse = {  };
	local areas_unused = {  };
	local badges_inuse = {  };
	local badges_unused = {  };
	local badge_size = BADGE_BASE_SIZE;
	local timer_armed = false;
	local stale = false;
	-->		function predef
		local Badge_OnEnter, Badge_OnLeave, Badge_OnClick;
	-->		--	hover / tooltip / click
		local function QuestColor(ordinal)
			return PALETTE[((ordinal or 1) - 1) % #PALETTE + 1];
		end
		local function SetBadgeHover(badge, hover)
			if hover then
				badge.bg:SetVertexColor(1.0, 0.82, 0.0, 1.0);
				badge.text:SetTextColor(0.1, 0.1, 0.1);
				badge.glow:Show();
			else
				local color = badge.color;
				badge.bg:SetVertexColor(0.1, 0.1, 0.1, 0.9);
				badge.text:SetTextColor(color[1], color[2], color[3]);
				badge.glow:Hide();
			end
		end
		--	quest ~= nil: its shapes at full strength and in front, every other quest's dimmed
		local function SetQuestFocus(quest)
			for area, _ in next, areas_inuse do
				if quest == nil then
					area:SetAlpha(IDLE_ALPHA);
					area:SetFrameLevel(area.level);
				elseif area.quest == quest then
					area:SetAlpha(FOCUS_ALPHA);
					area:SetFrameLevel(area.level + 1);
				else
					area:SetAlpha(DIM_ALPHA);
					area:SetFrameLevel(area.level);
				end
			end
		end
		local function AnchorTooltipToCursor()
			local x, y = GetCursorPosition();
			local scale = UIParent:GetEffectiveScale();
			GameTooltip:ClearAllPoints();
			GameTooltip:SetPoint("LEFT", UIParent, "BOTTOMLEFT", x / scale + TOOLTIP_OFFSET_X, y / scale);
		end
		local function Hover_OnUpdate(self)
			if GameTooltip:IsOwned(self) then
				AnchorTooltipToCursor();
			end
		end
		local function ShowTooltip(owner, quest)
			local qmeta = __MAIN_META[quest];
			if qmeta == nil then
				return;
			end
			GameTooltip:SetOwner(owner, "ANCHOR_NONE");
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
			AnchorTooltipToCursor();
			owner:SetScript("OnUpdate", Hover_OnUpdate);
		end
		local function HideTooltip(owner)
			owner:SetScript("OnUpdate", nil);
			MT.OnLeave(owner);
		end
		function Badge_OnEnter(self)
			SetBadgeHover(self, true);
			SetQuestFocus(self.quest);
			ShowTooltip(self, self.quest);
		end
		function Badge_OnLeave(self)
			SetBadgeHover(self, false);
			SetQuestFocus(nil);
			HideTooltip(self);
		end
		function Badge_OnClick(self)
			local index = GetQuestLogIndexByID(self.quest);
			if index ~= nil and index > 0 then
				ShowUIPanel(QuestLogFrame);
				QuestLog_SetSelection(index);		--	expands a collapsed header itself
			end
		end
	-->		--	frames
		local function NewArea()
			local area = next(areas_unused);
			if area == nil then
				area = CreateFrame('FRAME', nil, wrap);		--	no mouse: the map underneath stays fully interactive
				area.tris = {  };
				area.edges = {  };
				area.num_quads = 0;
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
			for index = 1, area.num_quads do
				area.tris[index]:Hide();
				area.edges[index]:Hide();
			end
			area.num_quads = 0;
			area:Hide();
		end
		local function NewBadge()
			local badge = next(badges_unused);
			if badge == nil then
				badge = CreateFrame('BUTTON', nil, wrap);
				badge:SetScript("OnEnter", Badge_OnEnter);
				badge:SetScript("OnLeave", Badge_OnLeave);
				badge:SetScript("OnClick", Badge_OnClick);
				local glow = badge:CreateTexture(nil, "BACKGROUND", nil, -1);
				glow:SetPoint("CENTER");
				glow:SetTexture(BADGE_GLOW_TEXTURE);
				glow:SetVertexColor(1.0, 0.82, 0.0, 0.8);
				badge.glow = glow;
				local bg = badge:CreateTexture(nil, "BACKGROUND");
				bg:SetAllPoints();
				bg:SetTexture(BADGE_TEXTURE);
				badge.bg = bg;
				local text = badge:CreateFontString(nil, "OVERLAY", "GameFontNormal");
				text:SetPoint("CENTER");
				badge.text = text;
			else
				badges_unused[badge] = nil;
			end
			badges_inuse[badge] = 1;
			return badge;
		end
		local function ReleaseBadge(badge)
			badges_inuse[badge] = nil;
			badges_unused[badge] = 1;
			badge.quest = nil;
			badge:SetScript("OnUpdate", nil);
			badge:Hide();
		end
		local function ReleaseAll()
			for area, _ in next, areas_inuse do
				ReleaseArea(area);
			end
			for badge, _ in next, badges_inuse do
				ReleaseBadge(badge);
			end
		end
		--	moves the corners of a 1x1 texture anchored at the area's top-left onto four points
		--	given in local coords with y growing downward: upper-left, lower-left, upper-right, lower-right
		local function SetQuad(tex, x1, y1, x2, y2, x3, y3, x4, y4)
			tex:SetVertexOffset(1, x1, -y1);			--	natural (0, 0)
			tex:SetVertexOffset(2, x2, 1 - y2);		--	natural (0, -1)
			tex:SetVertexOffset(3, x3 - 1, -y3);		--	natural (1, 0)
			tex:SetVertexOffset(4, x4 - 1, 1 - y4);	--	natural (1, -1)
			tex:Show();
		end
		local function GetQuad(area, list, sublevel)
			local index = area.num_quads;
			local tex = list[index];
			if tex == nil then
				tex = area:CreateTexture(nil, "ARTWORK", nil, sublevel);
				tex:SetPoint("TOPLEFT", area, "TOPLEFT", 0, 0);
				tex:SetSize(1, 1);
				list[index] = tex;
			end
			return tex;
		end
		--	one fan triangle (apex o) and one outline strip for the hull edge a -> b
		local function AddEdge(area, color, ox, oy, ax, ay, bx, by)
			area.num_quads = area.num_quads + 1;
			local tri = GetQuad(area, area.tris, 0);
			tri:SetColorTexture(color[1], color[2], color[3], FILL_ALPHA);
			SetQuad(tri, ox, oy, ax, ay, bx, by, bx, by);	--	corners 3 and 4 coincide: half the quad collapses
			local edge = GetQuad(area, area.edges, 1);	--	always created so tris and edges stay index-aligned
			local dx, dy = bx - ax, by - ay;
			local len = sqrt(dx * dx + dy * dy);
			if len > 0 then
				local nx, ny = -dy / len * OUTLINE_WIDTH * 0.5, dx / len * OUTLINE_WIDTH * 0.5;
				edge:SetColorTexture(color[1], color[2], color[3], OUTLINE_ALPHA);
				SetQuad(edge, ax + nx, ay + ny, ax - nx, ay - ny, bx + nx, by + ny, bx - nx, by - ny);
			else
				edge:Hide();
			end
		end
		--	hull vertices in map-% units; sx, sy convert to canvas pixels
		local function DrawArea(quest, color, hull, sx, sy, level)
			local num = #hull;
			local minx, miny, maxx, maxy = hull[1][1], hull[1][2], hull[1][1], hull[1][2];
			local ox, oy = 0, 0;
			for index = 1, num do
				local v = hull[index];
				if v[1] < minx then minx = v[1]; end
				if v[2] < miny then miny = v[2]; end
				if v[1] > maxx then maxx = v[1]; end
				if v[2] > maxy then maxy = v[2]; end
				ox = ox + v[1];
				oy = oy + v[2];
			end
			local area = NewArea();
			area.quest = quest;
			area.level = level;
			area:SetFrameLevel(level);
			area:SetAlpha(IDLE_ALPHA);
			area:ClearAllPoints();
			area:SetPoint("TOPLEFT", mapCanvas, "TOPLEFT", minx * sx, -miny * sy);
			area:SetSize(max((maxx - minx) * sx, 1), max((maxy - miny) * sy, 1));
			--	fan apex: mean of the hull vertices, inside any convex polygon
			ox, oy = (ox / num - minx) * sx, (oy / num - miny) * sy;
			for index = 1, num do
				local a, b = hull[index], hull[index % num + 1];
				AddEdge(area, color, ox, oy, (a[1] - minx) * sx, (a[2] - miny) * sy, (b[1] - minx) * sx, (b[2] - miny) * sy);
			end
			area:Show();
		end
		local function SetBadgeSize(badge)
			badge:SetSize(badge_size, badge_size);
			badge.glow:SetSize(badge_size * BADGE_GLOW_SCALE, badge_size * BADGE_GLOW_SCALE);
			badge.text:SetFont(BADGE_FONT, floor(badge_size * 0.55 + 0.5), "OUTLINE");
		end
		local function ByOrdinal(a, b)
			return (a.ordinal or huge) < (b.ordinal or huge);
		end
		--	spots: { { quest, ordinal, color, px, py }, ... } in canvas pixels; badges that would
		--	sit on each other are pushed to the right, lower quest numbers keep their spot
		local function PlaceBadges(spots, level)
			tsort(spots, ByOrdinal);
			local min_dist = badge_size + BADGE_GAP;
			for i = 2, #spots do
				local spot = spots[i];
				local moved, guard = true, 0;
				while moved and guard < 8 do
					moved, guard = false, guard + 1;
					for j = 1, i - 1 do
						local other = spots[j];
						local dx, dy = spot.px - other.px, spot.py - other.py;
						if sqrt(dx * dx + dy * dy) < min_dist then
							spot.px = other.px + min_dist;
							moved = true;
						end
					end
				end
			end
			for index = 1, #spots do
				local spot = spots[index];
				local badge = NewBadge();
				badge.quest = spot.quest;
				badge.color = spot.color;
				badge:SetFrameLevel(level + BADGE_LEVEL_OFS);
				badge:ClearAllPoints();
				badge:SetPoint("CENTER", mapCanvas, "TOPLEFT", spot.px, -spot.py);
				SetBadgeSize(badge);
				badge.text:SetText(spot.ordinal ~= nil and spot.ordinal or "?");
				SetBadgeHover(badge, false);
				badge:Show();
			end
		end
	-->		--	data
		--	[quest] = { coord, ... } for every quest with an unfinished objective drawn on this map,
		--	plus [coord] = uuid so a quest's shapes can follow each mob or object type separately
		local function CollectQuestPoints(map)
			local byQuest = {  };
			local owner = {  };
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
											local coord = coords[index];
											points[#points + 1] = coord;
											owner[coord] = uuid;
										end
									end
								end
							end
						end
					end
				end
			end
			return byQuest, owner;
		end
		--	one shape per mob/object type in the cluster, so a quest shows where each target lives
		local function DrawClusterShapes(quest, color, cluster, owner, sx, sy, level)
			local groups = {  };
			for index = 1, #cluster do
				local point = cluster[index];
				local group = groups[owner[point]];
				if group == nil then
					group = {  };
					groups[owner[point]] = group;
				end
				group[#group + 1] = point;
			end
			for _, group in next, groups do
				local hull = MT.AreaPaddedHull(group, AREA_PAD);
				if #hull >= 3 then
					DrawArea(quest, color, hull, sx, sy, level);
				end
			end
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
			local spots = {  };
			local byQuest, owner = CollectQuestPoints(map);
			for quest, points in next, byQuest do
				local ordinal = __MAIN_META[quest].ordinal;
				local color = QuestColor(ordinal);
				local clusters = MT.AreaCluster(points, CLUSTER_DIST);
				for index = 1, #clusters do
					local cluster = clusters[index];
					DrawClusterShapes(quest, color, cluster, owner, sx, sy, level);
					local cx, cy = MT.AreaCentroid(cluster);
					spots[#spots + 1] = { quest = quest, ordinal = ordinal, color = color, px = cx * sx, py = cy * sy, };
				end
			end
			PlaceBadges(spots, level);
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
			for badge, _ in next, badges_inuse do
				SetBadgeSize(badge);
			end
		end
--
