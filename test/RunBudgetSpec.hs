-- | One deadline per run on every backend, and coherence answers that survive it.
module RunBudgetSpec (spec) where

import Test.Hspec
import Solver
import Data.IORef (modifyIORef', newIORef, readIORef)
import GHC.Clock (getMonotonicTime)
import System.Directory (findExecutable)
import System.Timeout (timeout)

limitOf :: Int -> SolverOptions
limitOf secs = defaultSolverOptions { optTimeoutSeconds = Just secs }

timed :: IO a -> IO (a, Double)
timed act = do
    t0 <- getMonotonicTime
    r <- act
    t1 <- getMonotonicTime
    return (r, t1 - t0)

-- | Three concepts: the first is satisfiable, the second empty, the third out of reach.
hardThird :: String
hardThird = unlines
    [ "(set-logic ALL)", "(declare-const p Bool)"
    , "(push 1)", "(assert p)", "(check-sat)", "(pop 1)"
    , "(push 1)", "(assert (and p (not p)))", "(check-sat)", "(pop 1)"
    , "(push 1)", "(declare-const x Int) (declare-const y Int) (declare-const z Int)"
    , "(assert (> x 0)) (assert (> y 0)) (assert (> z 0))"
    , "(assert (= (+ (* x x x) (* y y y)) (* z z z)))", "(check-sat)", "(pop 1)" ]

spec :: Spec
spec = describe "Run budget and partial coherence results" $ do
    describe "shared deadline" $ do
        it "does not restart a clock that is running" $ do
            opts <- startRun (limitOf 5)
            again <- startRun opts
            again `shouldBe` opts
            left <- remainingSeconds opts
            left `shouldSatisfy` (\s -> s > 4 && s <= 5)

        it "gives a second solver call only what the first one left" $ do
            opts <- startRun (limitOf 1)
            (r, secs) <- timed $ do
                first <- runFinished opts "sleep" "sleep" (const ["60"]) ""
                second <- runFinished opts "sleep" "sleep" (const ["60"]) ""
                return (first, second)
            r `shouldBe` (Right (Finished "" True), Right (Finished "" True))
            -- Two separate limits would take at least 2 * (1 + grace) seconds.
            secs `shouldSatisfy` (< fromIntegral (2 * (1 + wallClockGraceSeconds)))

        it "tells the solver the whole seconds left, never less than one" $ do
            opts <- startRun (limitOf 7)
            r <- runFinished opts "echo" "echo" (\n -> ["sat", show n]) ""
            fmap finOutput r `shouldBe` Right "sat 7\n"

    describe "output of a stopped solver" $ do
        it "keeps the lines printed before the kill" $ do
            opts <- startRun (limitOf 1)
            r <- timeout 10000000 (runFinished opts "sh" "sh" (const ["-c", "echo sat; echo unsat; exec sleep 60"]) "")
            r `shouldBe` Just (Right (Finished "sat\nunsat\n" True))

        it "still answers a single question with unknown" $ do
            r <- runBinary (limitOf 1) "sh" "sh" (const ["-c", "echo sat; exec sleep 60"]) ""
            fmap (take 1 . words) r `shouldBe` Right ["unknown"]

        mapM_ realSolver [("z3", Z3), ("cvc5", CVC5)]

    describe "coherenceFromSmt" $ do
        let names = ["A", "B", "C"]
        it "keeps decided concepts when the run was killed" $
            coherenceFromSmt names (Finished "sat\nunsat\n" True)
                `shouldBe` Right (CoherenceReport ["B"] ["A"] [("C", "time limit reached")])
        it "keeps decided concepts when z3 ends with timeout" $
            coherenceFromSmt names (Finished "unsat\ntimeout\n" False)
                `shouldBe` Right (CoherenceReport ["A"] [] [("B", "time limit reached"), ("C", "time limit reached")])
        it "keeps the others when the solver gives up on one" $
            coherenceFromSmt names (Finished "sat\nunknown\nunsat\n" False)
                `shouldBe` Right (CoherenceReport ["C"] ["A"] [("B", "solver answered unknown")])
        it "refuses missing answers when no limit explains them" $
            coherenceFromSmt names (Finished "sat\nunsat\n" False) `shouldSatisfy` isLeft'
        it "refuses extra answers, even from a stopped run" $
            coherenceFromSmt names (Finished "sat\nsat\nsat\nsat\n" True) `shouldSatisfy` isLeft'
        it "refuses every answer after an error, even from a stopped run" $
            coherenceFromSmt names (Finished "sat\n(error \"line 3\")\nsat\n" True) `shouldSatisfy` isLeft'

    describe "sweepConcepts" $ do
        it "does not let a hard first concept starve the others, and retries it" $ do
            opts <- startRun (limitOf 60)
            calls <- newIORef []
            let check o c = do
                    left <- remainingSeconds o
                    modifyIORef' calls ((c, left) :)
                    return (Right (if c == "Hard" && left < 30 then ConceptOutOfTime else if c == "B" then ConceptEmpty else ConceptSatisfiable))
            r <- sweepConcepts opts check ["Hard", "A", "B"]
            r `shouldBe` Right (CoherenceReport ["B"] ["Hard", "A"] [])
            map fst . reverse <$> readIORef calls `shouldReturn` ["Hard", "A", "B", "Hard"]
        it "starts nothing once the time is used up" $ do
            opts <- startRun (limitOf 1)
            _ <- runFinished opts "sleep" "sleep" (const ["60"]) ""
            r <- sweepConcepts opts (\_ _ -> fail "must not run") ["A", "B"]
            r `shouldBe` Right (CoherenceReport [] [] [("A", "time limit reached"), ("B", "time limit reached")])
        it "stops at a backend failure" $ do
            r <- sweepConcepts (limitOf 5) (\_ _ -> return (Left (SolverFailed "broken"))) ["A"]
            r `shouldBe` Left (SolverFailed "broken")

    describe "coherenceMessages" $ do
        it "gives the all-clear only when every concept was decided" $ do
            coherenceMessages (CoherenceReport [] ["A"] []) `shouldBe` ["✅ All concepts are satisfiable (0 empty concepts)."]
            unlines (coherenceMessages (CoherenceReport [] ["A"] [("B", "time limit reached")]))
                `shouldNotContain` "All concepts are satisfiable"
        it "names empty and undecided concepts together" $ do
            let out = unlines (coherenceMessages (CoherenceReport ["E"] ["A"] [("B", "time limit reached")]))
            out `shouldContain` "empty concept(s): E"
            out `shouldContain` "1 of 3 concept(s) could not be decided"
            out `shouldContain` "B (time limit reached)"
  where
    isLeft' = either (const True) (const False)
    realSolver (name, p) = it ("recovers the finished concepts from " ++ name ++ " at its limit") $ do
        exe <- findExecutable name
        case exe of
            Nothing -> pendingWith (name ++ " not found in PATH")
            Just _ -> do
                r <- runCoherenceText (limitOf 2) p hardThird
                fmap (\rep -> (cohEmpty rep, cohSatisfiable rep, map fst (cohUndecided rep))) r
                    `shouldBe` Right (["B"], ["A"], ["C"])
    runCoherenceText opts p input = do
        r <- runFinishedWith opts p input
        return (either (Left . show) (coherenceFromSmt ["A", "B", "C"]) r)
