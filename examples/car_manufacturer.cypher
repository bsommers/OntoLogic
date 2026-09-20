// Nodes and Hierarchy
MERGE (n:OntologyClass {name: 'Asset'});
MERGE (n:OntologyClass {name: 'Vehicle'})
MERGE (p:OntologyClass {name: 'Asset'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'SUV'})
MERGE (p:OntologyClass {name: 'Vehicle'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'Sedan'})
MERGE (p:OntologyClass {name: 'Vehicle'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'Truck'})
MERGE (p:OntologyClass {name: 'Vehicle'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'Equipment'})
MERGE (p:OntologyClass {name: 'Asset'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'Station'})
MERGE (p:OntologyClass {name: 'Equipment'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'Robot'})
MERGE (p:OntologyClass {name: 'Equipment'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'WeldingRobot'})
MERGE (p:OntologyClass {name: 'Robot'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'PaintingRobot'})
MERGE (p:OntologyClass {name: 'Robot'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'AssemblyRobot'})
MERGE (p:OntologyClass {name: 'Robot'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'Scanner'})
MERGE (p:OntologyClass {name: 'Equipment'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'OpticalScanner'})
MERGE (p:OntologyClass {name: 'Scanner'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'LaserScanner'})
MERGE (p:OntologyClass {name: 'Scanner'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'BluewristScanner'})
MERGE (p:OntologyClass {name: 'LaserScanner'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'SafetySystem'})
MERGE (p:OntologyClass {name: 'Equipment'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'LightCurtain'})
MERGE (p:OntologyClass {name: 'SafetySystem'})
MERGE (n)-[:SUBCLASS_OF]->(p);
// Constraints
CREATE CONSTRAINT IF NOT EXISTS FOR (n:`Vehicle`) REQUIRE n.`vin` IS NOT NULL;
CREATE CONSTRAINT IF NOT EXISTS FOR (n:`Vehicle`) REQUIRE n.`model_year` IS NOT NULL;
CREATE CONSTRAINT IF NOT EXISTS FOR (n:`Vehicle`) REQUIRE n.`weld_count` IS NOT NULL;
CREATE CONSTRAINT IF NOT EXISTS FOR (n:`Vehicle`) REQUIRE n.`is_painted` IS NOT NULL;
CREATE CONSTRAINT IF NOT EXISTS FOR (n:`Vehicle`) REQUIRE n.`is_quality_approved` IS NOT NULL;
CREATE CONSTRAINT IF NOT EXISTS FOR (n:`Vehicle`) REQUIRE n.`paint_color` IS NOT NULL;
CREATE CONSTRAINT IF NOT EXISTS FOR (n:`Station`) REQUIRE n.`station_id` IS NOT NULL;
CREATE CONSTRAINT IF NOT EXISTS FOR (n:`Equipment`) REQUIRE n.`is_active` IS NOT NULL;
CREATE CONSTRAINT IF NOT EXISTS FOR (n:`Equipment`) REQUIRE n.`temperature` IS NOT NULL;
CREATE CONSTRAINT IF NOT EXISTS FOR (n:`Robot`) REQUIRE n.`current_job` IS NOT NULL;
CREATE CONSTRAINT IF NOT EXISTS FOR (n:`Scanner`) REQUIRE n.`defect_detected` IS NOT NULL;
CREATE CONSTRAINT IF NOT EXISTS FOR (n:`Scanner`) REQUIRE n.`scan_resolution_microns` IS NOT NULL;
CREATE CONSTRAINT IF NOT EXISTS FOR (n:`SafetySystem`) REQUIRE n.`barrier_active` IS NOT NULL;
// Axiom Validations
// Axiom validation: SUV weld_count gte 5000
MATCH (n:`SUV`) WHERE NOT (n.`weld_count` >= 5000) RETURN elementId(n) AS invalid_node_id;
// Axiom validation: Sedan weld_count gte 3000
MATCH (n:`Sedan`) WHERE NOT (n.`weld_count` >= 3000) RETURN elementId(n) AS invalid_node_id;
// Axiom validation: BluewristScanner scan_resolution_microns lt 50
MATCH (n:`BluewristScanner`) WHERE NOT (n.`scan_resolution_microns` < 50) RETURN elementId(n) AS invalid_node_id;
