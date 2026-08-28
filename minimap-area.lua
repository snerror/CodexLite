--[[--
	Quest areas on the minimap.
	The same quest clusters as on the world map (MT.MapAreaCollectClusters), converted to
	world yards and drawn around the player, clipped to the minimap shape.  Shapes are laid
	out once per zoom level and only shifted while walking; a rotating minimap re-lays them
	out in place.  Hovering a shape focuses its quest and shows the tooltip beside the
	cursor; clicks and the wheel fall through to the minimap.  No badges here.
--]]--
local __addon, __private = ...;
local MT = __private.MT;
local CT = __private.CT;
local VT = __private.VT;
local DT = __private.DT;

-->		upvalue
	local next = next;
	local max, abs = math.max, math.abs;
	local CreateFrame = CreateFrame;
	local Minimap = Minimap;

-->
MT.BuildEnv("minimap-area");
-->		constant
	local CULL_RADIUS = 2.0;			--	shapes farther than this many visible radii from the player are hidden
	local RELAYOUT_DIST = 0.5;			--	walk this fraction of the visible radius and the layout is refreshed
	local MASK_TEXTURE = [[Interface\CharacterFrame\TempPortraitAlphaMask]];
-->
	local wrap = CreateFrame('FRAME', nil, VT.MAP_MM_WRAP);
	wrap:SetSize(1, 1);
	wrap:SetPoint("CENTER");
	local shapes = {  };				--	shapes[index] follows items[index]
	local num_shapes = 0;
	local items = nil;					--	clusters of the current map, hull in world yards
	local items_map = nil;
	local dirty = true;
	local ref_x, ref_y, ref_kx, ref_ky = nil, nil, nil, nil;	--	player position and yards->pixels of the current layout
	local focus_quest = nil;
	-->		--	hover
		local function ApplyFocus()
			local alpha = MT.MapAreaAlpha;
			for index = 1, num_shapes do
				local shape = shapes[index];
				if focus_quest == nil then
					shape:SetAlpha(alpha.IDLE);
					shape:SetFrameLevel(shape.level);
				elseif shape.quest == focus_quest then
					shape:SetAlpha(alpha.FOCUS);
					shape:SetFrameLevel(shape.level + 1);
				else
					shape:SetAlpha(alpha.DIM);
					shape:SetFrameLevel(shape.level);
				end
			end
		end
		local function Shape_OnEnter(self)
			focus_quest = self.quest;
			ApplyFocus();
			MT.MapAreaShowTooltip(self, self.quest);
		end
		local function Shape_OnLeave(self)
			focus_quest = nil;
			ApplyFocus();
			MT.MapAreaHideTooltip(self);
		end
		local function Shape_OnMouseWheel(self, delta)	--	minimap zoom keeps working over a shape
			local handler = Minimap:GetScript("OnMouseWheel");
			if handler ~= nil then
				handler(Minimap, delta);
			end
		end
	-->		--	frames
		local function GetShape(index)
			local shape = shapes[index];
			if shape == nil then
				shape = CreateFrame('FRAME', nil, wrap);
				shape:EnableMouse(true);
				if shape.SetPropagateMouseClicks ~= nil then
					shape:SetPropagateMouseClicks(true);	--	ping, tracking menu and dragging reach the minimap
				end
				shape:SetScript("OnEnter", Shape_OnEnter);
				shape:SetScript("OnLeave", Shape_OnLeave);
				shape:EnableMouseWheel(true);
				shape:SetScript("OnMouseWheel", Shape_OnMouseWheel);
				local mask = shape:CreateMaskTexture();
				mask:SetAllPoints(Minimap);
				mask:SetTexture(MASK_TEXTURE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE");
				shape.mask = mask;
				MT.MapAreaInitShape(shape);
				shapes[index] = shape;
			end
			return shape;
		end
		local function HideAll()
			for index = 1, num_shapes do
				local shape = shapes[index];
				shape.quest = nil;
				shape:SetScript("OnUpdate", nil);
				shape:Hide();
			end
			num_shapes = 0;
			ref_x = nil;
		end
	-->		--	data
		local function BuildItems(map)
			local built = {  };
			if map ~= nil then
				local clusters = MT.MapAreaCollectClusters(map);
				for index = 1, #clusters do
					local item = clusters[index];
					local hull = {  };
					for k = 1, #item.hull do
						local v = item.hull[k];
						local _, wx, wy = MT.GetWorldPositionFromZonePosition(map, v[1] * 0.01, v[2] * 0.01);
						if wx == nil then
							hull = nil;
							break;
						end
						hull[k] = { wx, wy, };
					end
					if hull ~= nil then
						built[#built + 1] = { quest = item.quest, color = item.color, hull = hull, };
					end
				end
			end
			return built;
		end
		--	lays every shape out around (cx, cy) in world yards; kx, ky convert yards to pixels
		local function Layout(cx, cy, kx, ky, hsize, rsin, rcos)
			local level = Minimap:GetFrameLevel() + 1;	--	over the terrain, under minimap buttons and CodexLite's pins
			wrap:SetFrameLevel(level);
			local cull = hsize * CULL_RADIUS;
			for index = 1, #items do
				local item = items[index];
				local shape = GetShape(index);
				local hull = item.hull;
				local num = #hull;
				local points = {  };
				local minx, miny, maxx, maxy = nil, nil, nil, nil;
				local near = false;
				for k = 1, num do
					local dx, dy = hull[k][1] - cx, hull[k][2] - cy;
					if abs(dx) < cull and abs(dy) < cull then
						near = true;
					end
					if rsin ~= nil then
						dx, dy = dx * rsin - dy * rcos, dx * rcos + dy * rsin;
					end
					--	same mapping as the pins: world dx to the left, world dy up; local y grows down
					local px, py = -kx * dx, -ky * dy;
					points[k] = { px, py, };
					if minx == nil or px < minx then minx = px; end
					if miny == nil or py < miny then miny = py; end
					if maxx == nil or px > maxx then maxx = px; end
					if maxy == nil or py > maxy then maxy = py; end
				end
				shape.quest = item.quest;
				shape.level = level;
				if near then
					for k = 1, num do
						points[k][1] = points[k][1] - minx;
						points[k][2] = points[k][2] - miny;
					end
					shape:ClearAllPoints();
					shape:SetPoint("TOPLEFT", wrap, "CENTER", minx, -miny);
					shape:SetSize(max(maxx - minx, 1), max(maxy - miny, 1));
					MT.MapAreaDrawShape(shape, item.color, points);
					shape:Show();
				else
					shape:Hide();
				end
			end
			for index = #items + 1, num_shapes do
				shapes[index].quest = nil;
				shapes[index]:Hide();
			end
			num_shapes = #items;
			ref_x, ref_y, ref_kx, ref_ky = cx, cy, kx, ky;
			ApplyFocus();
		end
	-->		--	extern method
		function MT.MinimapAreaMarkDirty()
			dirty = true;
			MT.MinimapForceUpdate();
		end
		--	called from map.lua's minimap update whenever the player moved, zoomed or turned
		function MT.MinimapAreaUpdate(px, py, hsize, hwidth, hheight, is_rotate, rsin, rcos)
			if not VT.SETTING.minimap_quest_area or px == nil or hsize == nil or hsize <= 0 then
				if num_shapes > 0 then
					HideAll();
				end
				return;
			end
			local map = VT.PlayerMapID;
			if dirty or map ~= items_map then
				items = BuildItems(map);
				items_map = map;
				dirty = false;
				ref_x = nil;
			end
			local kx, ky = hwidth / hsize, hheight / hsize;
			if is_rotate then
				Layout(px, py, kx, ky, hsize, rsin, rcos);
				wrap:SetPoint("CENTER", Minimap, "CENTER", 0, 0);
			else
				if ref_x == nil or kx ~= ref_kx or ky ~= ref_ky or abs(px - ref_x) > hsize * RELAYOUT_DIST or abs(py - ref_y) > hsize * RELAYOUT_DIST then
					Layout(px, py, kx, ky, hsize, nil, nil);
				end
				wrap:SetPoint("CENTER", Minimap, "CENTER", -kx * (ref_x - px), ky * (ref_y - py));
			end
		end
--
