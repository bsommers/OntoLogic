module OwlSpec (spec) where

import Test.Hspec
import OntoLogic
import Emitters.Owl (emitOwl)
import Data.List (isInfixOf)

spec :: Spec
spec = do
  describe "OWL Emitter" $ do
    it "emits well-formed XML with standard RDF/OWL namespaces" $ do
      let reg = Registry
                  { concepts = [("Asset", Nothing), ("Device", Just "Asset")]
                  , axioms = []
                  , properties = [Property "serial_number" "Asset" "String"]
                  }
          xml = emitOwl reg
      xml `shouldSatisfy` isInfixOf "xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\""
      xml `shouldSatisfy` isInfixOf "xmlns:owl=\"http://www.w3.org/2002/07/owl#\""
      xml `shouldSatisfy` isInfixOf "xmlns:rdfs=\"http://www.w3.org/2000/01/rdf-schema#\""
      xml `shouldSatisfy` isInfixOf "<owl:Ontology"
      xml `shouldSatisfy` isInfixOf "<owl:Class rdf:about=\"#Asset\"/>"
      xml `shouldSatisfy` isInfixOf "<owl:Class rdf:about=\"#Device\"><rdfs:subClassOf rdf:resource=\"#Asset\"/></owl:Class>"
      xml `shouldSatisfy` isInfixOf "</rdf:RDF>"
