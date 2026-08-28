--[[--
	Unit tests for map-area-geometry.lua (pure Lua, no WoW API).
	Run from the addon root:   lua5.1 tests/geometry_test.lua
	(or via tests/run_lupa.py when no Lua binary is installed)
--]]--
local private = { MT = {  }, CT = {  }, VT = {  }, DT = {  }, };
local chunk = assert(loadfile("map-area-geometry.lua"));
chunk("CodexLite-Snerror", private);
local MT = private.MT;

local passed, failed = 0, 0;
local function check(name, cond, detail)
	if cond then
		passed = passed + 1;
	else
		failed = failed + 1;
		print("FAIL: " .. name .. (detail ~= nil and ("  -- " .. tostring(detail)) or ""));
	end
end
local function P(x, y) return { x, y, }; end
local function dist(ax, ay, bx, by) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2); end
local function signedArea(poly)		--	shoelace, in the input coordinate system
	local a = 0;
	local n = #poly;
	for i = 1, n do
		local p, q = poly[i], poly[i % n + 1];
		a = a + p[1] * q[2] - q[1] * p[2];
	end
	return a * 0.5;
end
local function contains(poly, x, y)	--	independent ray-cast, so the tests don't trust the module for verification
	local inside = false;
	local n = #poly;
	local j = n;
	for i = 1, n do
		local xi, yi, xj, yj = poly[i][1], poly[i][2], poly[j][1], poly[j][2];
		if ((yi > y) ~= (yj > y)) and (x < (xj - xi) * (y - yi) / (yj - yi) + xi) then
			inside = not inside;
		end
		j = i;
	end
	return inside;
end
local function sameSet(cluster, source)
	if #cluster ~= #source then return false; end
	for i = 1, #source do
		local found = false;
		for j = 1, #cluster do
			if cluster[j] == source[i] then found = true; break; end
		end
		if not found then return false; end
	end
	return true;
end

-->		AreaCluster
do
	local clusters = MT.AreaCluster({  }, 8);
	check("cluster: empty input -> no clusters", #clusters == 0, #clusters);
end
do
	local p = P(10, 10);
	local clusters = MT.AreaCluster({ p, }, 8);
	check("cluster: single point -> one cluster of one", #clusters == 1 and #clusters[1] == 1 and clusters[1][1] == p);
end
do
	local clusters = MT.AreaCluster({ P(10, 10), P(12, 12), }, 8);
	check("cluster: two points 3 apart -> one cluster", #clusters == 1 and #clusters[1] == 2);
end
do	--	Duskwood shape: two groups ~20 apart
	local A = { P(33, 58), P(35, 60), P(34, 63), P(36, 56), };
	local B = { P(55, 50), P(57, 45), P(58, 54), P(54, 47), };
	local input = { A[1], B[1], A[2], B[2], A[3], B[3], A[4], B[4], };
	local clusters = MT.AreaCluster(input, 8);
	check("cluster: two far groups -> two clusters", #clusters == 2, #clusters);
	if #clusters == 2 then
		local ok = (sameSet(clusters[1], A) and sameSet(clusters[2], B)) or (sameSet(clusters[1], B) and sameSet(clusters[2], A));
		check("cluster: membership preserved", ok);
	end
end
do	--	chain: each link < threshold, whole chain > threshold
	local chain = { P(0, 0), P(5, 0), P(10, 0), P(15, 0), P(20, 0), P(25, 0), P(30, 0), };
	local clusters = MT.AreaCluster(chain, 8);
	check("cluster: chain joins into one cluster (single linkage)", #clusters == 1 and #clusters[1] == 7, #clusters);
	local split = MT.AreaCluster(chain, 4);
	check("cluster: chain splits when threshold < link", #split == 7, #split);
end

-->		AreaPaddedHull
do
	local hull = MT.AreaPaddedHull({ P(50, 50), }, 2);
	check("hull: single point -> 8 vertices", #hull == 8, #hull);
	local within = true;
	for i = 1, #hull do
		if dist(hull[i][1], hull[i][2], 50, 50) > 2 + 1e-6 then within = false; end
	end
	check("hull: single point vertices within pad", within);
	check("hull: single point is inside", contains(hull, 50, 50));
end
do
	local corners = { P(0, 0), P(10, 0), P(10, 10), P(0, 10), };
	local hull = MT.AreaPaddedHull({ corners[1], corners[2], corners[3], corners[4], P(5, 5), }, 0);
	check("hull: square+interior, pad 0 -> 4 vertices", #hull == 4, #hull);
	check("hull: positive orientation", signedArea(hull) > 0, signedArea(hull));
	local allCorners = true;
	for i = 1, #hull do
		local hit = false;
		for j = 1, 4 do
			if math.abs(hull[i][1] - corners[j][1]) < 1e-9 and math.abs(hull[i][2] - corners[j][2]) < 1e-9 then hit = true; end
		end
		if not hit then allCorners = false; end
	end
	check("hull: vertices are exactly the corners", allCorners);
end
do
	local pts = { P(0, 0), P(5, 0), P(10, 0), };
	local hull = MT.AreaPaddedHull(pts, 1);
	check("hull: collinear points padded -> area > 0", signedArea(hull) > 0, signedArea(hull));
	check("hull: collinear points all inside", contains(hull, 0, 0) and contains(hull, 5, 0) and contains(hull, 10, 0));
end
do
	math.randomseed(42);
	local pts = {  };
	for i = 1, 50 do
		pts[i] = P(math.random() * 100, math.random() * 100);
	end
	local hull = MT.AreaPaddedHull(pts, 1.5);
	local allInside = true;
	for i = 1, 50 do
		if not contains(hull, pts[i][1], pts[i][2]) then allInside = false; end
	end
	check("hull: 50 random points all inside padded hull", allInside);
	check("hull: random hull is convex (positive turns)", (function()
		local n = #hull;
		for i = 1, n do
			local a, b, c = hull[i], hull[i % n + 1], hull[(i + 1) % n + 1];
			local cross = (b[1] - a[1]) * (c[2] - a[2]) - (b[2] - a[2]) * (c[1] - a[1]);
			if cross < -1e-9 then return false; end
		end
		return true;
	end)());
end

-->		AreaPolygonsOverlap (convex polygons, positive orientation)
do
	local sqA = MT.AreaPaddedHull({ P(0, 0), P(10, 0), P(10, 10), P(0, 10), }, 0);
	local sqFar = MT.AreaPaddedHull({ P(20, 0), P(30, 0), P(30, 10), P(20, 10), }, 0);
	local sqShift = MT.AreaPaddedHull({ P(5, 5), P(15, 5), P(15, 15), P(5, 15), }, 0);
	local sqInside = MT.AreaPaddedHull({ P(3, 3), P(5, 3), P(5, 5), P(3, 5), }, 0);
	check("overlap: separated squares -> false", not MT.AreaPolygonsOverlap(sqA, sqFar));
	check("overlap: shifted squares -> true", MT.AreaPolygonsOverlap(sqA, sqShift));
	check("overlap: small square inside big one -> true", MT.AreaPolygonsOverlap(sqA, sqInside));
	check("overlap: symmetric", MT.AreaPolygonsOverlap(sqInside, sqA) and not MT.AreaPolygonsOverlap(sqFar, sqA));
	--	bounding boxes overlap, polygons do not: B sits beyond A's hypotenuse x + y = 10
	local triA = MT.AreaPaddedHull({ P(0, 0), P(10, 0), P(0, 10), }, 0);
	local triB = MT.AreaPaddedHull({ P(10, 10), P(6, 10), P(10, 6), }, 0);
	check("overlap: bbox-overlapping triangles that miss -> false", not MT.AreaPolygonsOverlap(triA, triB));
	local triC = MT.AreaPaddedHull({ P(10, 10), P(2, 6), P(6, 2), }, 0);	--	its lower-left edge lies on x + y = 8
	check("overlap: triangles that cross the hypotenuse -> true", MT.AreaPolygonsOverlap(triA, triC));
end

-->		AreaCentroid
do
	local cx, cy = MT.AreaCentroid({ P(0, 0), P(10, 0), P(10, 10), P(0, 10), });
	check("centroid: mean of points", math.abs(cx - 5) < 1e-9 and math.abs(cy - 5) < 1e-9, tostring(cx) .. "," .. tostring(cy));
end

print(string.format("%d passed, %d failed", passed, failed));
if failed > 0 then os.exit(1); end
