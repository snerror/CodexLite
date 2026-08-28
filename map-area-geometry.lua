--[[--
	Quest-area geometry: pure Lua, no WoW API.
	Groups objective coordinates into clusters and builds padded convex hulls
	for drawing quest areas on the world map.  Tested by tests/geometry_test.lua.
--]]--
local __addon, __private = ...;
local MT = __private.MT;

-->		upvalue
	local cos, sin, pi, huge = math.cos, math.sin, math.pi, math.huge;
	local tsort = table.sort;

-->
	--	points are any tables with [1] = x, [2] = y (map coords, 0-100)
	--	Single linkage: two points share a cluster when a chain of points, each within
	--	`threshold` of the next, connects them.  Clusters keep input order of first appearance.
	function MT.AreaCluster(points, threshold)
		local clusters = {  };
		local n = #points;
		if n == 0 then
			return clusters;
		end
		local t2 = threshold * threshold;
		local parent = {  };
		for i = 1, n do
			parent[i] = i;
		end
		local function find(i)
			while parent[i] ~= i do
				parent[i] = parent[parent[i]];
				i = parent[i];
			end
			return i;
		end
		for i = 1, n - 1 do
			local p = points[i];
			local px, py = p[1], p[2];
			for j = i + 1, n do
				local q = points[j];
				local dx, dy = q[1] - px, q[2] - py;
				if dx * dx + dy * dy <= t2 then
					local ri, rj = find(i), find(j);
					if ri ~= rj then
						parent[rj] = ri;
					end
				end
			end
		end
		local byRoot = {  };
		for i = 1, n do
			local root = find(i);
			local cluster = byRoot[root];
			if cluster == nil then
				cluster = {  };
				byRoot[root] = cluster;
				clusters[#clusters + 1] = cluster;
			end
			cluster[#cluster + 1] = points[i];
		end
		return clusters;
	end

	local function cross(o, a, b)
		return (a[1] - o[1]) * (b[2] - o[2]) - (a[2] - o[2]) * (b[1] - o[1]);
	end
	local function lessXY(a, b)
		if a[1] == b[1] then
			return a[2] < b[2];
		end
		return a[1] < b[1];
	end
	--	Andrew's monotone chain.  Returns vertices with positive signed area
	--	(counter-clockwise for y-up), dropping duplicate and collinear points.
	local function ConvexHull(points)
		local n = #points;
		if n == 0 then
			return {  };
		elseif n == 1 then
			return { { points[1][1], points[1][2], }, };
		end
		local sorted = {  };
		for i = 1, n do
			sorted[i] = points[i];
		end
		tsort(sorted, lessXY);
		local hull = {  };
		local k = 0;
		for i = 1, n do
			local p = sorted[i];
			while k >= 2 and cross(hull[k - 1], hull[k], p) <= 0 do
				hull[k] = nil;
				k = k - 1;
			end
			k = k + 1;
			hull[k] = p;
		end
		local lower = k + 1;
		for i = n - 1, 1, -1 do
			local p = sorted[i];
			while k >= lower and cross(hull[k - 1], hull[k], p) <= 0 do
				hull[k] = nil;
				k = k - 1;
			end
			k = k + 1;
			hull[k] = p;
		end
		hull[k] = nil;		--	last vertex repeats the first
		return hull;
	end

	local OCTAGON = {  };
	for i = 0, 7 do
		local a = (i + 0.5) * pi / 4;
		OCTAGON[i + 1] = { cos(a), sin(a), };
	end
	--	Convex hull of the points, grown outward by `pad` on every side.
	--	Padding surrounds each hull vertex with an octagon of radius `pad` and hulls those,
	--	so one or two points still yield a real polygon.
	function MT.AreaPaddedHull(points, pad)
		if #points == 0 then
			return {  };
		end
		if pad == nil or pad <= 0 then
			return ConvexHull(points);
		end
		local base = ConvexHull(points);
		local expanded = {  };
		for i = 1, #base do
			local p = base[i];
			for k = 1, 8 do
				local o = OCTAGON[k];
				expanded[#expanded + 1] = { p[1] + o[1] * pad, p[2] + o[2] * pad, };
			end
		end
		return ConvexHull(expanded);
	end

	--	true when any projection axis taken from the edges of `a` keeps the two apart
	local function SeparatedByEdgesOf(a, b)
		local n = #a;
		for i = 1, n do
			local p, q = a[i], a[i % n + 1];
			local nx, ny = p[2] - q[2], q[1] - p[1];
			local amin, amax = huge, -huge;
			for k = 1, n do
				local d = a[k][1] * nx + a[k][2] * ny;
				if d < amin then amin = d; end
				if d > amax then amax = d; end
			end
			local bmin, bmax = huge, -huge;
			for k = 1, #b do
				local d = b[k][1] * nx + b[k][2] * ny;
				if d < bmin then bmin = d; end
				if d > bmax then bmax = d; end
			end
			if amax < bmin or bmax < amin then
				return true;
			end
		end
		return false;
	end
	--	Separating axis test for two convex polygons; touching counts as overlapping.
	function MT.AreaPolygonsOverlap(a, b)
		if #a < 3 or #b < 3 then
			return false;
		end
		return not (SeparatedByEdgesOf(a, b) or SeparatedByEdgesOf(b, a));
	end

	function MT.AreaCentroid(points)
		local n = #points;
		if n == 0 then
			return nil;
		end
		local sx, sy = 0, 0;
		for i = 1, n do
			sx = sx + points[i][1];
			sy = sy + points[i][2];
		end
		return sx / n, sy / n;
	end
