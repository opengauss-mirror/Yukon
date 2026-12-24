set client_min_messages to WARNING;

-- Test temp table isolation, standalone _ValidateTopologyRings re-entrancy,
-- and error-recovery re-entrancy for ValidateTopology and AsTopoJSON.

SELECT topology.CreateTopology('t_tmp_safe', 4326) > 0;
SELECT count(*) FROM topology.TopoGeo_AddPolygon(
  't_tmp_safe', 'SRID=4326;POLYGON((0 0,10 0,10 10,0 10,0 0))'::public.geometry
);
CREATE TABLE t_tmp_safe.feat (id serial PRIMARY KEY);
SELECT topology.AddTopoGeometryColumn('t_tmp_safe', 't_tmp_safe', 'feat', 'tg', 'POLYGON');
INSERT INTO t_tmp_safe.feat(tg) VALUES (
  topology.toTopoGeom('SRID=4326;POLYGON((0 0,10 0,10 10,0 10,0 0))'::public.geometry, 't_tmp_safe', 1)
);

-- 1. Caller pre-creates temp tables with historic/common names: must not conflict or be dropped
CREATE TEMP TABLE shell_check (v int); INSERT INTO shell_check VALUES (10);
CREATE TEMP TABLE hole_check (v int);  INSERT INTO hole_check VALUES (20);
CREATE TEMP TABLE face_check (v int);  INSERT INTO face_check VALUES (30);
CREATE TEMP TABLE _postgis_topology_astopojson_tmp_edges (v int); INSERT INTO _postgis_topology_astopojson_tmp_edges VALUES (40);

SELECT 'val_with_caller_temps', count(*) FROM topology.ValidateTopology('t_tmp_safe');
SELECT 'tj_with_caller_temps', topology.AsTopoJSON(tg, NULL) LIKE '{ "type": "MultiPolygon", "arcs": [%' FROM t_tmp_safe.feat;

SELECT 'caller_temps_sum',
  (SELECT v FROM pg_temp.shell_check) +
  (SELECT v FROM pg_temp.hole_check) +
  (SELECT v FROM pg_temp.face_check) +
  (SELECT v FROM pg_temp._postgis_topology_astopojson_tmp_edges);

DROP TABLE pg_temp.shell_check, pg_temp.hole_check, pg_temp.face_check, pg_temp._postgis_topology_astopojson_tmp_edges;

-- 2. Direct standalone _ValidateTopologyRings calls twice in same session
SELECT 'rings_direct_1', count(*) FROM topology._ValidateTopologyRings('t_tmp_safe');
SELECT 'rings_direct_2', count(*) FROM topology._ValidateTopologyRings('t_tmp_safe');
SELECT 'leftover_after_rings', count(*)
FROM pg_catalog.pg_class
WHERE relnamespace = pg_catalog.pg_my_temp_schema()
  AND relname LIKE '_postgis_topology_%';

-- 3. AsTopoJSON mid-execution error (after temp table creation) followed by valid call in same session
CREATE TABLE t_tmp_safe.bad_edgemap (wrong_col int);
SELECT topology.AsTopoJSON(tg, 't_tmp_safe.bad_edgemap') FROM t_tmp_safe.feat;
SELECT 'tj_after_error', topology.AsTopoJSON(tg, NULL) LIKE '{ "type": "MultiPolygon", "arcs": [%' FROM t_tmp_safe.feat;
SELECT 'leftover_after_tj_err', count(*)
FROM pg_catalog.pg_class
WHERE relnamespace = pg_catalog.pg_my_temp_schema()
  AND relname LIKE '_postgis_topology_%';

-- 4. ValidateTopology errors (nonexistent & broken topology) followed by valid call in same session
SELECT * FROM topology.ValidateTopology('no_such_topo_xyz');
SELECT topology.CreateTopology('t_tmp_broken', 4326) > 0;
ALTER TABLE t_tmp_broken.face DROP COLUMN mbr;
SELECT * FROM topology.ValidateTopology('t_tmp_broken');
SELECT 'val_after_error', count(*) FROM topology.ValidateTopology('t_tmp_safe');
SELECT 'leftover_after_val_err', count(*)
FROM pg_catalog.pg_class
WHERE relnamespace = pg_catalog.pg_my_temp_schema()
  AND relname LIKE '_postgis_topology_%';

SELECT topology.DropTopology('t_tmp_safe');
SELECT topology.DropTopology('t_tmp_broken');
