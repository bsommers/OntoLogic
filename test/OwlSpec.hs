module OwlSpec (spec) where

import Test.Hspec
import OntoLogic
import Emitters.Owl (emitOwl)
import Data.List (isInfixOf)
import System.Process (readProcessWithExitCode)
import System.Exit (ExitCode(..))

spec :: Spec
spec = do
  describe "OWL Emitter" $ do
    it "emits well-formed XML with standard RDF/OWL namespaces" $ do
      let reg = Registry
                  { concepts = [("Asset", Nothing), ("Device", Just "Asset")]
                  , axioms = []
                  , properties = [Property "serial_number" "Asset" PTString]
                  , relations = []
                  , imports = []
                  , namespaces = []
                  }
          xml = emitOwl reg
      xml `shouldSatisfy` isInfixOf "xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\""
      xml `shouldSatisfy` isInfixOf "xmlns:owl=\"http://www.w3.org/2002/07/owl#\""
      xml `shouldSatisfy` isInfixOf "xmlns:rdfs=\"http://www.w3.org/2000/01/rdf-schema#\""
      xml `shouldSatisfy` isInfixOf "<owl:Ontology"
      xml `shouldSatisfy` isInfixOf "<owl:Class rdf:about=\"#Asset\"/>"
      xml `shouldSatisfy` isInfixOf "<owl:Class rdf:about=\"#Device\"><rdfs:subClassOf rdf:resource=\"#Asset\"/></owl:Class>"
      xml `shouldSatisfy` isInfixOf "</rdf:RDF>"

    it "emitted OWL passes python3 xml.etree well-formedness validation" $ do
      let reg = Registry
                  { concepts = [("Machine", Nothing), ("Mixer", Just "Machine")]
                  , axioms = []
                  , properties = [Property "rpm" "Mixer" PTInteger]
                  , relations = []
                  , imports = []
                  , namespaces = []
                  }
          xml = emitOwl reg
      (exitCode, _, stderr) <- readProcessWithExitCode "python3" ["-c", "import xml.etree.ElementTree as ET, sys; ET.fromstring(sys.stdin.read())"] xml
      exitCode `shouldBe` ExitSuccess
      stderr `shouldBe` ""

