module Emitters.Owl where

import OntoLogic

emitOwl :: Registry -> String
emitOwl reg = emitOwlWithBase (resolveBaseIri Nothing reg) reg

emitOwlWithBase :: String -> Registry -> String
emitOwlWithBase base reg =
    xmlHeader base (namespaces reg) ++
    ontologyHeader base ++
    concatMap emitClass (concepts reg) ++
    concatMap emitProperty (properties reg) ++
    concatMap emitRelation (relations reg) ++
    xmlFooter

xmlHeader :: String -> [NamespaceDecl] -> String
xmlHeader base customNs =
    "<?xml version=\"1.0\"?>\n" ++
    "<rdf:RDF xmlns=\"" ++ base ++ "#\"\n" ++
    "         xml:base=\"" ++ base ++ "\"\n" ++
    "         xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\"\n" ++
    "         xmlns:rdfs=\"http://www.w3.org/2000/01/rdf-schema#\"\n" ++
    "         xmlns:owl=\"http://www.w3.org/2002/07/owl#\"" ++
    concatMap (\ns -> "\n         xmlns:" ++ nsPrefix ns ++ "=\"" ++ maybe (nsPrefix ns ++ "#") id (nsUri ns) ++ "\"") customNs ++ ">\n"

ontologyHeader :: String -> String
ontologyHeader base = "    <owl:Ontology rdf:about=\"" ++ base ++ "\"/>\n"

xmlFooter :: String
xmlFooter = "</rdf:RDF>\n"

emitClass :: (Name, Maybe Name) -> String
emitClass (name, Nothing) = "    <owl:Class rdf:about=\"#" ++ name ++ "\"/>\n"
emitClass (name, Just parent) = "    <owl:Class rdf:about=\"#" ++ name ++ "\"><rdfs:subClassOf rdf:resource=\"#" ++ parent ++ "\"/></owl:Class>\n"

emitProperty :: Property -> String
emitProperty p = "    <owl:DatatypeProperty rdf:about=\"#" ++ propName p ++ "\">\n" ++
                 "        <rdfs:domain rdf:resource=\"#" ++ domain p ++ "\"/>\n" ++
                 "    </owl:DatatypeProperty>\n"

emitRelation :: Relation -> String
emitRelation r = "    <owl:ObjectProperty rdf:about=\"#" ++ relName r ++ "\">\n" ++
                 "        <rdfs:domain rdf:resource=\"#" ++ relDomain r ++ "\"/>\n" ++
                 "        <rdfs:range rdf:resource=\"#" ++ relRange r ++ "\"/>\n" ++
                 "    </owl:ObjectProperty>\n"
