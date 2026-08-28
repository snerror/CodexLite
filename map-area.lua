--[[--
	Quest areas on the world map.
	For every quest on the current map the objective coordinates are clustered and each
	cluster becomes a padded convex hull.  Hulls that overlap are merged into one area, so
	areas never overlap; an area carries one numbered badge per quest (position in the
	quest log).  Hovering highlights and shows the objectives in a tooltip that follows the
	cursor, clicking a badge opens that quest in the quest log.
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
	local tremove, tsort = table.remove, table.sort;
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
	local FILL_ALPHA, OUTLINE_ALPHA = 0.60, 0.95;
	local OUTLINE_WIDTH = 2.0;			--	canvas pixels at normal zoom
	local IDLE_ALPHA, HOVER_ALPHA = 0.6, 1.0;	--	multiplies fill and outline; hover brightens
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
	local BADGE_GAP = 2;				--	between badges of one area when their spots coincide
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
	local badge_size = BADGE_BASE_SIZE;
	local timer_armed = false;
	local stale = false;
	-->		function predef
		local Area_OnEnter, Area_OnLeave, Area_OnMouseWheel, Badge_OnEnter, Badge_OnLeave, Badge_OnClick;
	-->		--	hover / tooltip / click
		local function QuestColor(ordinal)
			return PALETTE[((ordinal or 1) - 1) % #PALETTE + 1];
		end
		local function SetFillHover(area, hover)
			area.fill:SetAlpha(hover and HOVER_ALPHA or IDLE_ALPHA);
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
		--	every area holding the quest lights up, so a quest split in two places reads as one
		local function SetQuestFillHover(quest, hover)
			for area, _ in next, areas_inuse do
				if area.quests[quest] then
					SetFillHover(area, hover);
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
		local function AddQuestLines(quest)
			local qmeta = __MAIN_META[quest];
			if qmeta == nil then
				return;
			end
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
		end
		local function ShowTooltip(owner, quest_list)
			GameTooltip:SetOwner(owner, "ANCHOR_NONE");
			for index = 1, #quest_list do
				if index > 1 then
					GameTooltip:AddLine(" ");
				end
				AddQuestLines(quest_list[index]);
			end
			GameTooltip:Show();
			AnchorTooltipToCursor();
			owner:SetScript("OnUpdate", Hover_OnUpdate);
		end
		local function HideTooltip(owner)
			owner:SetScript("OnUpdate", nil);
			MT.OnLeave(owner);
		end
		function Area_OnEnter(self)
			SetFillHover(self, true);
			for index = 1, self.num_badges do
				SetBadgeHover(self.badges[index], true);
			end
			ShowTooltip(self, self.quest_list);
		end
		function Area_OnLeave(self)
			SetFillHover(self, false);
			for index = 1, self.num_badges do
				SetBadgeHover(self.badges[index], false);
			end
			HideTooltip(self);
		end
		function Area_OnMouseWheel(self, delta)	--	zoom keeps working over an area
			local container = WorldMapFrame.ScrollContainer;
			if container ~= nil and container.OnMouseWheel ~= nil then
				container:OnMouseWheel(delta);
			end
		end
		function Badge_OnEnter(self)
			SetBadgeHover(self, true);
			SetQuestFillHover(self.quest, true);
			ShowTooltip(self, self.quest_list);
		end
		function Badge_OnLeave(self)
			SetBadgeHover(self, false);
			SetQuestFillHover(self.quest, false);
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
				area.edges = {  };
				area.num_quads = 0;
				area.badges = {  };
				area.num_badges = 0;
				area.quests = {  };
			else
				areas_unused[area] = nil;
			end
			areas_inuse[area] = 1;
			return area;
		end
		local function NewBadge(area)
			local index = area.num_badges + 1;
			area.num_badges = index;
			local badge = area.badges[index];
			if badge == nil then
				badge = CreateFrame('BUTTON', nil, area);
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
				badge.quest_list = {  };
				area.badges[index] = badge;
			end
			return badge;
		end
		local function ReleaseArea(area)
			areas_inuse[area] = nil;
			areas_unused[area] = 1;
			area:SetScript("OnUpdate", nil);
			for index = 1, area.num_quads do
				area.tris[index]:Hide();
				area.edges[index]:Hide();
			end
			area.num_quads = 0;
			for index = 1, area.num_badges do
				local badge = area.badges[index];
				badge:SetScript("OnUpdate", nil);
				badge:Hide();
			end
			area.num_badges = 0;
			area.quests = {  };
			area.quest_list = nil;
			area:Hide();
		end
		local function ReleaseAll()
			for area, _ in next, areas_inuse do
				ReleaseArea(area);
			end
		end
		--	moves the corners of a 1x1 texture anchored at the fill's top-left onto four points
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
				tex = area.fill:CreateTexture(nil, "ARTWORK", nil, sublevel);
				tex:SetPoint("TOPLEFT", area.fill, "TOPLEFT", 0, 0);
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
		local function SetBadgeSize(badge)
			badge:SetSize(badge_size, badge_size);
			badge.glow:SetSize(badge_size * BADGE_GLOW_SCALE, badge_size * BADGE_GLOW_SCALE);
			badge.text:SetFont(BADGE_FONT, floor(badge_size * 0.55 + 0.5), "OUTLINE");
		end
		local function ByOrdinal(a, b)
			return (a.ordinal or huge) < (b.ordinal or huge);
		end
		--	group: { hull = vertices, members = { { quest, ordinal, cx, cy }, ... } }, coords in map-% units
		local function DrawArea(group, sx, sy, level)
			local hull, members = group.hull, group.members;
			tsort(members, ByOrdinal);
			local minx, miny, maxx, maxy = hull[1][1], hull[1][2], hull[1][1], hull[1][2];
			for index = 2, #hull do
				local v = hull[index];
				if v[1] < minx then minx = v[1]; end
				if v[2] < miny then miny = v[2]; end
				if v[1] > maxx then maxx = v[1]; end
				if v[2] > maxy then maxy = v[2]; end
			end
			local color = QuestColor(members[1].ordinal);
			local area = NewArea();
			area:SetFrameLevel(level);
			area.fill:SetFrameLevel(level);
			area:ClearAllPoints();
			area:SetPoint("TOPLEFT", mapCanvas, "TOPLEFT", minx * sx, -miny * sy);
			area:SetSize(max((maxx - minx) * sx, 1), max((maxy - miny) * sy, 1));
			--	fan apex: mean of the hull vertices, inside any convex polygon
			local num = #hull;
			local ox, oy = 0, 0;
			for index = 1, num do
				ox = ox + hull[index][1];
				oy = oy + hull[index][2];
			end
			ox, oy = (ox / num - minx) * sx, (oy / num - miny) * sy;
			for index = 1, num do
				local a, b = hull[index], hull[index % num + 1];
				AddEdge(area, color, ox, oy, (a[1] - minx) * sx, (a[2] - miny) * sy, (b[1] - minx) * sx, (b[2] - miny) * sy);
			end
			SetFillHover(area, false);
			--	one badge per quest at its own cluster centre, pushed right when spots coincide
			local quest_list = {  };
			for index = 1, #members do
				local member = members[index];
				quest_list[index] = member.quest;
				area.quests[member.quest] = true;
				local bx, by = (member.cx - minx) * sx, (member.cy - miny) * sy;
				for prev = 1, index - 1 do
					local other = area.badges[prev];
					local dx, dy = bx - other.px, by - other.py;
					if sqrt(dx * dx + dy * dy) < badge_size then
						bx = other.px + badge_size + BADGE_GAP;
					end
				end
				local badge = NewBadge(area);
				badge.quest = member.quest;
				badge.quest_list[1] = member.quest;
				badge.color = QuestColor(member.ordinal);
				badge.px, badge.py = bx, by;
				badge:SetFrameLevel(level + BADGE_LEVEL_OFS);
				badge:ClearAllPoints();
				badge:SetPoint("CENTER", area, "TOPLEFT", bx, -by);
				SetBadgeSize(badge);
				badge.text:SetText(member.ordinal ~= nil and member.ordinal or "?");
				SetBadgeHover(badge, false);
				badge:Show();
			end
			area.quest_list = quest_list;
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
		--	one group per quest cluster, then groups whose hulls overlap are merged until none do
		local function BuildGroups(byQuest)
			local groups = {  };
			for quest, points in next, byQuest do
				local ordinal = __MAIN_META[quest].ordinal;
				local clusters = MT.AreaCluster(points, CLUSTER_DIST);
				for index = 1, #clusters do
					local cluster = clusters[index];
					local hull = MT.AreaPaddedHull(cluster, AREA_PAD);
					if #hull >= 3 then
						local cx, cy = MT.AreaCentroid(cluster);
						groups[#groups + 1] = { hull = hull, members = { { quest = quest, ordinal = ordinal, cx = cx, cy = cy, }, }, };
					end
				end
			end
			local merged = true;
			while merged do		--	restart the scan after every merge: the grown hull may touch others
				merged = false;
				for i = 1, #groups - 1 do
					local gi = groups[i];
					for j = i + 1, #groups do
						local gj = groups[j];
						if MT.AreaPolygonsOverlap(gi.hull, gj.hull) then
							local vertices = {  };
							for k = 1, #gi.hull do vertices[#vertices + 1] = gi.hull[k]; end
							for k = 1, #gj.hull do vertices[#vertices + 1] = gj.hull[k]; end
							gi.hull = MT.AreaPaddedHull(vertices, 0);
							for k = 1, #gj.members do gi.members[#gi.members + 1] = gj.members[k]; end
							tremove(groups, j);
							merged = true;
							break;
						end
					end
					if merged then
						break;
					end
				end
			end
			return groups;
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
			local groups = BuildGroups(CollectQuestPoints(map));
			for index = 1, #groups do
				DrawArea(groups[index], sx, sy, level);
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
				for index = 1, area.num_badges do
					SetBadgeSize(area.badges[index]);
				end
			end
		end
--
