set client_min_messages to WARNING;

-- Test topologies with special schema names requiring SQL identifier quoting:
-- double quotes, single quotes, spaces, uppercase, SQL reserved words, and non-ASCII UTF-8.

CREATE FUNCTION pg_temp.test_special_topology(tname text) RETURNS text AS $$
DECLARE
  lid int;
  tg topology.TopoGeometry;
  eid int;
  nid int;
  new_eid int;
  err_cnt int;
  face_edges int;
  ring_edges int;
  area float8;
  gml_out text;
  json_out text;
  simp_geom public.geometry;
BEGIN
  PERFORM topology.CreateTopology(tname, 4326);

  PERFORM * FROM topology.TopoGeo_AddPolygon(
    tname, public.ST_GeomFromText('POLYGON((0 0,10 0,10 10,0 10,0 0))', 4326)
  );
  PERFORM * FROM topology.TopoGeo_AddLinestring(
    tname, public.ST_GeomFromText('LINESTRING(0 5,10 5)', 4326)
  );
  PERFORM topology.TopoGeo_AddPoint(
    tname, public.ST_GeomFromText('POINT(5 2.5)', 4326)
  );

  nid := topology.GetNodeByPoint(tname, public.ST_GeomFromText('POINT(5 2.5)', 4326), 0);
  IF nid IS NULL OR nid <= 0 THEN
    RAISE EXCEPTION 'GetNodeByPoint failed for %', tname;
  END IF;

  eid := topology.GetEdgeByPoint(tname, public.ST_GeomFromText('POINT(5 5)', 4326), 0);
  nid := topology.ST_ModEdgeSplit(tname, eid, public.ST_GeomFromText('POINT(5 5)', 4326));
  EXECUTE format('SELECT edge_id FROM %I.edge_data WHERE start_node = $1 AND edge_id != $2', tname)
    INTO new_eid USING nid, eid;
  PERFORM topology.ST_ModEdgeHeal(tname, eid, new_eid);

  area := public.ST_Area(topology.ST_GetFaceGeometry(tname, 1));
  SELECT count(*) INTO face_edges FROM topology.ST_GetFaceEdges(tname, 1);
  SELECT count(*) INTO ring_edges FROM topology.GetRingEdges(tname, 1);
  IF area <= 0 OR face_edges < 1 OR ring_edges < 1 THEN
    RAISE EXCEPTION 'Face/ring check failed for % (area=%, face_edges=%, ring_edges=%)',
      tname, area, face_edges, ring_edges;
  END IF;

  EXECUTE format('CREATE TABLE %I.feat (id serial primary key)', tname);
  lid := topology.AddTopoGeometryColumn(tname, tname, 'feat', 'tg', 'POLYGON');
  tg := topology.toTopoGeom(
    public.ST_GeomFromText('POLYGON((0 0,10 0,10 5,0 5,0 0))', 4326), tname, lid
  );
  EXECUTE format('INSERT INTO %I.feat(tg) VALUES ($1)', tname) USING tg;

  gml_out := topology.AsGML(tg);
  IF gml_out IS NULL OR gml_out NOT LIKE '<gml:TopoSurface>%</gml:TopoSurface>' THEN
    RAISE EXCEPTION 'AsGML content check failed for %: %', tname, gml_out;
  END IF;

  json_out := topology.AsTopoJSON(tg, NULL);
  IF json_out IS NULL OR json_out NOT LIKE '{ "type": "MultiPolygon", "arcs": [%' THEN
    RAISE EXCEPTION 'AsTopoJSON content check failed for %: %', tname, json_out;
  END IF;

  simp_geom := topology.ST_Simplify(tg, 0.1);
  IF simp_geom IS NULL OR NOT public.ST_IsValid(simp_geom) OR public.ST_Area(simp_geom) <> 50 THEN
    RAISE EXCEPTION 'ST_Simplify content check failed for %: %', tname, public.ST_AsText(simp_geom);
  END IF;

  SELECT count(*) INTO err_cnt FROM topology.ValidateTopology(tname);
  IF err_cnt <> 0 THEN
    RAISE EXCEPTION 'ValidateTopology failed for % with % errors', tname, err_cnt;
  END IF;

  SELECT count(*) INTO err_cnt FROM topology.ValidateTopologyRelation(tname);
  IF err_cnt <> 0 THEN
    RAISE EXCEPTION 'ValidateTopologyRelation failed for % with % errors', tname, err_cnt;
  END IF;

  RETURN 'ok|' || tname;
END
$$ LANGUAGE plpgsql;

SELECT pg_temp.test_special_topology('topo"test');
SELECT topology.DropTopology('topo"test');

SELECT pg_temp.test_special_topology('topo''quote');
SELECT topology.DropTopology('topo''quote');

SELECT pg_temp.test_special_topology('Topo Upper');
SELECT topology.DropTopology('Topo Upper');

SELECT pg_temp.test_special_topology('select');
SELECT topology.DropTopology('select');

SELECT pg_temp.test_special_topology('拓扑_测试');
SELECT topology.DropTopology('拓扑_测试');
