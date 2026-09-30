{-# LANGUAGE OverloadedStrings #-}
module TPTPSpec (spec) where

import Test.Hspec
import Parser (parseRegistry)
import Text.Megaparsec (parse, errorBundlePretty)
import qualified Data.Text as T
import System.Directory (findExecutable)
import System.Process (readProcessWithExitCode)
import System.Exit (ExitCode(..))
import OntoLogic
import Emitters.TPTP (emitTPTP, emitTPTPSubsumption, emitTPTPCoherence)
import Targets (lookupTarget, targetEmit, defaultEmitOptions)

load :: String -> Registry
load src = either (error . errorBundlePretty) id (parse parseRegistry "t" (T.pack src))

spec :: Spec
spec = describe "TPTP First-Order Form (FOF) Emitter & Vampire Bridge" $ do
    let ontologySrc = unlines
          [ "(def-concept Device)"
          , "(def-property serial_number Device String :cardinality 1..1)"
          , "(def-concept Robot Device)"
          , "(def-property battery_level Robot Integer)"
          , "(def-relation manages Robot Device)"
          , "(forall (r) (implies (Robot r) (Device r)))"
          , "(forall (x y) (implies (manages x y) (and (Robot x) (Device y))))"
          ]
        reg = load ontologySrc

    it "emits subclass hierarchy axioms in TPTP FOF" $ do
        let tptp = emitTPTP reg
        tptp `shouldContain` "fof(subclass_Robot_Device, axiom, (! [X] : (is_Robot(X) => is_Device(X))))."

    it "emits relation domain and range axioms in TPTP FOF" $ do
        let tptp = emitTPTP reg
        tptp `shouldContain` "fof(rel_domain_manages, axiom, (! [X, Y] : (rel_manages(X, Y) => is_Robot(X))))."
        tptp `shouldContain` "fof(rel_range_manages, axiom, (! [X, Y] : (rel_manages(X, Y) => is_Device(Y))))."

    it "emits FOL axioms in valid TPTP FOF syntax" $ do
        let tptp = emitTPTP reg
        tptp `shouldContain` "fof(ax_1, axiom, (! [V_r] : (is_Robot(V_r) => is_Device(V_r))))."
        tptp `shouldContain` "fof(ax_2, axiom, (! [V_x] : (! [V_y] : (rel_manages(V_x, V_y) => (is_Robot(V_x) & is_Device(V_y))))))."

    it "emits subsumption conjecture in TPTP format" $ do
        let tptp = emitTPTPSubsumption reg "Robot" "Device"
        tptp `shouldContain` "fof(conjecture_subsumption, conjecture, (! [X] : (is_Robot(X) => is_Device(X))))."

    it "emits concept coherence check in TPTP format" $ do
        let tptp = emitTPTPCoherence reg "Robot"
        tptp `shouldContain` "fof(assert_nonempty_Robot, axiom, (? [X] : is_Robot(X)))."

    it "formats unmapped axiom warnings with TPTP comment prefix (%)" $ do
        let unmappedSrc = unlines
              [ "(def-concept A)"
              , "(def-concept B)"
              , "(forall (x y) (or (A x) (B y)))"
              ]
            unmappedReg = load unmappedSrc
            target = maybe (error "tptp target not found") id (lookupTarget "tptp")
            files = targetEmit target defaultEmitOptions unmappedReg
            tptp = concatMap snd files
        tptp `shouldContain` "% WARNING: The following axioms could not be mapped to field constraints:"
        tptp `shouldContain` "%   forall x (forall y (A(x) or B(y)))"

    it "proves theorems cleanly with vampire when installed" $ do
        mVampire <- findExecutable "vampire"
        case mVampire of
            Nothing -> pendingWith "vampire not installed"
            Just vampire -> do
                let tptp = emitTPTPSubsumption reg "Robot" "Device"
                (code, out, _err) <- readProcessWithExitCode vampire ["--mode", "casc", "-t", "2", "/dev/stdin"] tptp
                code `shouldBe` ExitSuccess
                out `shouldContain` "SZS status Theorem"
