// Component Semantic Binding: OntoLogic
MERGE (repo:Repository:DarkNode {
    id: 'repo://OntoLogic',
    name: 'OntoLogic',
    poset_tier: 20,
    stratum_name: 'Compilers & Formal Logic'
})
MERGE (dsf_factory:DSF:Concept {name: 'DarkSoftwareFactory'})
MERGE (repo)-[:INSTANCE_OF]->(dsf_factory);
