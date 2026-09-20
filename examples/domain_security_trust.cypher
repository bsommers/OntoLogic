// Nodes and Hierarchy
MERGE (n:OntologyClass {name: 'Entity'});
MERGE (n:OntologyClass {name: 'Continuant'})
MERGE (p:OntologyClass {name: 'Entity'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'IndependentContinuant'})
MERGE (p:OntologyClass {name: 'Continuant'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'MaterialEntity'})
MERGE (p:OntologyClass {name: 'IndependentContinuant'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'Object'})
MERGE (p:OntologyClass {name: 'MaterialEntity'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'Occurrent'})
MERGE (p:OntologyClass {name: 'Entity'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'Process'})
MERGE (p:OntologyClass {name: 'Occurrent'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'Role'})
MERGE (p:OntologyClass {name: 'Continuant'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'Function'})
MERGE (p:OntologyClass {name: 'Continuant'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'InformationContentEntity'})
MERGE (p:OntologyClass {name: 'Continuant'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'SoftwareComponent'});
MERGE (n:OntologyClass {name: 'SecurityArtifact'})
MERGE (p:OntologyClass {name: 'InformationContentEntity'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'DigitalCertificate'})
MERGE (p:OntologyClass {name: 'SecurityArtifact'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'PrivateKey'})
MERGE (p:OntologyClass {name: 'SecurityArtifact'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'PublicKey'})
MERGE (p:OntologyClass {name: 'SecurityArtifact'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'AccessControlList'})
MERGE (p:OntologyClass {name: 'SecurityArtifact'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'SecurityPolicy'})
MERGE (p:OntologyClass {name: 'SecurityArtifact'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'AuditLog'})
MERGE (p:OntologyClass {name: 'SecurityArtifact'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'ThreatModelEntity'})
MERGE (p:OntologyClass {name: 'InformationContentEntity'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'Vulnerability'})
MERGE (p:OntologyClass {name: 'ThreatModelEntity'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'AttackVector'})
MERGE (p:OntologyClass {name: 'ThreatModelEntity'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'Mitigation'})
MERGE (p:OntologyClass {name: 'ThreatModelEntity'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'SecurityProcess'})
MERGE (p:OntologyClass {name: 'Process'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'AuthenticationProcess'})
MERGE (p:OntologyClass {name: 'SecurityProcess'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'AuthorizationProcess'})
MERGE (p:OntologyClass {name: 'SecurityProcess'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'EncryptionProcess'})
MERGE (p:OntologyClass {name: 'SecurityProcess'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'KeyRotationProcess'})
MERGE (p:OntologyClass {name: 'SecurityProcess'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'PenetrationTestingProcess'})
MERGE (p:OntologyClass {name: 'SecurityProcess'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'SecurityRole'})
MERGE (p:OntologyClass {name: 'Role'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'CISORole'})
MERGE (p:OntologyClass {name: 'SecurityRole'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'SecurityAnalystRole'})
MERGE (p:OntologyClass {name: 'SecurityRole'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'AttackerRole'})
MERGE (p:OntologyClass {name: 'SecurityRole'})
MERGE (n)-[:SUBCLASS_OF]->(p);
MERGE (n:OntologyClass {name: 'TrustedEntity'})
MERGE (p:OntologyClass {name: 'Object'})
MERGE (n)-[:SUBCLASS_OF]->(p);
// Constraints
CREATE CONSTRAINT IF NOT EXISTS FOR (n:`DigitalCertificate`) REQUIRE n.`is_valid` IS NOT NULL;
CREATE CONSTRAINT IF NOT EXISTS FOR (n:`PrivateKey`) REQUIRE n.`key_length` IS NOT NULL;
CREATE CONSTRAINT IF NOT EXISTS FOR (n:`SoftwareComponent`) REQUIRE n.`has_vulnerability` IS NOT NULL;
CREATE CONSTRAINT IF NOT EXISTS FOR (n:`SecurityArtifact`) REQUIRE n.`encryption_enabled` IS NOT NULL;
CREATE CONSTRAINT IF NOT EXISTS FOR (n:`Vulnerability`) REQUIRE n.`risk_score` IS NOT NULL;
// Axiom Validations
// Axiom validation: PrivateKey key_length gte 2048
MATCH (n:`PrivateKey`) WHERE NOT (n.`key_length` >= 2048) RETURN elementId(n) AS invalid_node_id;
