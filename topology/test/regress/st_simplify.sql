set client_min_messages to WARNING;

SELECT CreateTopology('tt') > 0;
CREATE TABLE tt.areas(id serial, g geometry);
INSERT INTO tt.areas(g) VALUES ('POLYGON((0 0,1 1,1 3,0 4,-2 3,-1 1,0 0))'),
                               ('POLYGON((0 0,1 1,1 3,2 3,2 0,0 0))');
CREATE TEMP TABLE _test_layers AS SELECT 1 as id,
  AddTopoGeometryColumn('tt', 'tt', 'areas', 'tg', 'polygon') as layer_id;
SELECT 'L' || layer_id FROM _test_layers WHERE id = 1;
UPDATE tt.areas SET tg = toTopoGeom(g, 'tt', 1);

-- ensures this point won't be removed
SELECT 'N' || TopoGeo_addPoint('tt', 'POINT(1 3)');

SELECT 'S1',
  -- Point 1 3 is removed when simplifying the simple (unconstrained) geometry
  ST_Equals(ST_Simplify( g, 1), 'POLYGON((0 0,1 3,-2 3,0 0))'),
  ST_Equals(ST_Simplify(tg, 1), 'POLYGON((0 0,1 3,-2 3,0 0))')
FROM tt.areas WHERE id = 1;
SELECT 'S2',
  ST_Equals(ST_Simplify( g, 1), 'POLYGON((0 0,1 3,2 0,0 0))'),
  ST_Equals(ST_Simplify(tg, 1), 'POLYGON((0 0,1 3,2 0,0 0))')
FROM tt.areas WHERE id = 2;

-- Test hierarchical -- see http://trac.osgeo.org/postgis/ticket/2547

CREATE TABLE tt.bigareas(id serial, g geometry);
INSERT INTO _test_layers SELECT 2,
  AddTopoGeometryColumn('tt', 'tt', 'bigareas', 'tg', 'polygon', layer_id)
  FROM _test_layers WHERE id = 1;
SELECT 'L' || layer_id FROM _test_layers WHERE id = 2;
INSERT INTO tt.bigareas (tg) SELECT
  topology.CreateTopoGeom( 'tt', 3,
    (select layer_id from _test_layers where id = 2),
    TopoElementArray_agg(ARRAY[r.topogeo_id, r.layer_id]))
  FROM tt.relation r, _test_layers l1
  WHERE r.layer_id = l1.layer_id AND l1.id = 1
  GROUP BY r.topogeo_id ORDER BY r.topogeo_id;
UPDATE tt.bigareas a SET g = st_multi(o.g) FROM tt.areas o WHERE a.id = o.id;

SELECT 'HS1',
  -- Point 1 3 is removed when simplifying the simple (unconstrained) geometry
  ST_Equals(ST_Simplify( g, 1), 'POLYGON((0 0,1 3,-2 3,0 0))'),
  ST_Equals(ST_Simplify(tg, 1), 'POLYGON((0 0,1 3,-2 3,0 0))')
FROM tt.bigareas WHERE id = 1;
SELECT 'HS2',
  ST_Equals(ST_Simplify( g, 1), 'POLYGON((0 0,1 3,2 0,0 0))'),
  ST_Equals(ST_Simplify(tg, 1), 'POLYGON((0 0,1 3,2 0,0 0))')
FROM tt.bigareas WHERE id = 2;

-- Test COLLECTION (type=4) TopoGeometry simplification
CREATE TABLE tt.mixed(id serial, g geometry);
INSERT INTO _test_layers SELECT 3,
  AddTopoGeometryColumn('tt', 'tt', 'mixed', 'tg', 'collection')
  FROM _test_layers WHERE id = 1;
SELECT 'L' || layer_id FROM _test_layers WHERE id = 3;
INSERT INTO tt.mixed(g) VALUES
  ('GEOMETRYCOLLECTION(POLYGON((10 0,15 0.1,20 0,20 10,10 10,10 0)),LINESTRING(30 0,35 0.1,40 0),POINT(50 50))'),
  ('GEOMETRYCOLLECTION(POINT(60 60))'),
  ('GEOMETRYCOLLECTION(LINESTRING(70 0,75 0.1,80 0))'),
  ('GEOMETRYCOLLECTION(POLYGON((90 0,95 0.1,100 0,100 10,90 10,90 0)))'),
  ('GEOMETRYCOLLECTION EMPTY');
UPDATE tt.mixed SET tg = toTopoGeom(g, 'tt', (SELECT layer_id FROM _test_layers WHERE id = 3));
SELECT 'C1',
  GeometryType(ST_Simplify(tg, 0.5)),
  ST_IsValid(ST_Simplify(tg, 0.5)),
  ST_Equals(
    ST_Simplify(tg, 0.5),
    'GEOMETRYCOLLECTION(MULTIPOLYGON(((10 0,20 0,20 10,10 10,10 0))),MULTILINESTRING((30 0,40 0)),POINT(50 50))'
  )
FROM tt.mixed WHERE id = 1;
SELECT 'C2_tol0',
  GeometryType(ST_Simplify(tg, 0)),
  ST_IsValid(ST_Simplify(tg, 0)),
  ST_Equals(ST_Simplify(tg, 0), g)
FROM tt.mixed WHERE id = 1;
SELECT 'C3_pt',
  GeometryType(ST_Simplify(tg, 0.5)),
  ST_Equals(ST_Simplify(tg, 0.5), 'MULTIPOINT(60 60)')
FROM tt.mixed WHERE id = 2;
SELECT 'C4_ln',
  GeometryType(ST_Simplify(tg, 0.5)),
  ST_Equals(ST_Simplify(tg, 0.5), 'MULTILINESTRING((70 0,80 0))')
FROM tt.mixed WHERE id = 3;
SELECT 'C5_poly',
  GeometryType(ST_Simplify(tg, 0.5)),
  ST_Equals(ST_Simplify(tg, 0.5), 'MULTIPOLYGON(((90 0,100 0,100 10,90 10,90 0)))')
FROM tt.mixed WHERE id = 4;
SELECT 'C6_empty',
  ST_Simplify(tg, 0.5) IS NULL
FROM tt.mixed WHERE id = 5;

SELECT DropTopology('tt') IS NULL;
