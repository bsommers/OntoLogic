-- | v1.9 P0 ratchet: the ground-truth corpus on every backend, and Z3/CVC5
--   agreement over the shipped files. Both checks may only get better:
--
--   * a wrong verdict not listed in test/corpus/known-wrong.txt fails, and a
--     listed (file, backend) pair that is now right fails until it is removed;
--   * a Z3/CVC5 disagreement not listed in test/corpus/z3-cvc5-disagree.txt
--     fails, and a listed file whose answers now agree fails until removed.
--
--   Unknown, timeout and clean errors never fail here (scripts/scoreboard.sh
--   counts them). A backend that is not installed makes its cases pending.
--   The default gate uses short solver limits; ONTOLOGIC_CORPUS_FULL=1 uses the
--   limits the known-wrong list was measured with.
module CorpusSpec (spec) where

import Test.Hspec
import Control.Monad (filterM, forM, forM_, unless, when)
import qualified Data.Map as Map
import System.Directory (doesFileExist)
import System.Environment (lookupEnv)

import CorpusRunner

knownWrongPath :: FilePath
knownWrongPath = "test/corpus/known-wrong.txt"

disagreePath :: FilePath
disagreePath = "test/corpus/z3-cvc5-disagree.txt"

-- | (corpus seconds, agreement seconds): per-check solver limits.
limits :: Bool -> (Int, Int)
limits full = if full then (10, 10) else (3, 5)

spec :: Spec
spec = describe "Ground-truth corpus (v1.9 P0)" $ do
  full <- runIO ((== Just "1") <$> lookupEnv "ONTOLOGIC_CORPUS_FULL")
  let (secs, agreeSecs) = limits full
  files <- runIO listCorpusFiles
  parsed <- runIO (forM files (\f -> (,) f <$> readExpectation f))
  kwE <- runIO (readPairList knownWrongPath)
  listedDis <- runIO (readFileList disagreePath)
  avail <- runIO (filterM backendAvailable allBackends)
  let exps = [ (f, e) | (f, Right e) <- parsed ]
      scored = [ (f, e) | (f, e) <- exps, expVerdict e /= Nothing || not (null (expProves e)) ]
      knownWrong = either (const []) id kwE

  describe "expectation headers" $ do
    it "every corpus file has a well-formed '; expect' header" $ do
      let bad = [ err | (_, Left err) <- parsed ]
      unless (null bad) $ expectationFailure (unlines bad)
    it "the corpus keeps every soundness probe and conflict fixture" $
      length scored `shouldSatisfy` (>= 87)
    it "known-wrong.txt is well-formed and names only scored corpus files" $ do
      either expectationFailure (const (return ())) kwE
      let unknownFiles = [ f | (f, _) <- knownWrong, f `notElem` map fst scored ]
      unless (null unknownFiles) $
        expectationFailure ("not scored corpus files: " ++ show unknownFiles)
    it "z3-cvc5-disagree.txt names only existing files" $ do
      missing <- filterM (fmap not . doesFileExist) listedDis
      unless (null missing) $ expectationFailure ("missing: " ++ show missing)

  describe ("verdicts (-T " ++ show secs ++ ")") $
    beforeAll (runAll secs avail scored) $
      forM_ allBackends $ \b -> describe (backendName b) $
        if b `notElem` avail
          then it "all corpus files" $ \_ -> pendingWith (backendName b ++ " is not on PATH")
          else forM_ scored $ \(f, _) -> it f $ \results ->
            case Map.lookup (f, b) results of
              Nothing -> expectationFailure "no result"
              Just r -> do
                let listed = (f, b) `elem` knownWrong
                when (crOutcome r == OWrong && not listed) $
                  expectationFailure ("new wrong verdict on " ++ backendName b ++ ": " ++ crDetail r
                                      ++ "\n(a regression; do not add it to " ++ knownWrongPath ++ ")")
                when (crOutcome r == ORight && listed) $
                  expectationFailure ("now right on " ++ backendName b ++ ": remove '" ++ f ++ " "
                                      ++ backendName b ++ "' from " ++ knownWrongPath)

  describe ("Z3/CVC5 agreement over examples/, ontologic-lib/, test/fixtures/ (-T " ++ show agreeSecs ++ ")") $
    if not (all (`elem` avail) [BZ3, BCVC5])
      then it "all shipped files" $ pendingWith "needs both z3 and cvc5 on PATH"
      else do
        afiles <- runIO listAgreementFiles
        beforeAll (runAgreement agreeSecs afiles) $ do
          forM_ afiles $ \f -> it f $ \views ->
            case (Map.lookup (f, BZ3) views, Map.lookup (f, BCVC5) views) of
              (Just z, Just c) -> do
                let listed = f `elem` listedDis
                    comparable = isAnswer z && isAnswer c
                when (disagree z c && not listed) $
                  expectationFailure ("z3 and cvc5 disagree:\n  z3:   " ++ show z ++ "\n  cvc5: " ++ show c)
                when (listed && comparable && not (disagree z c)) $
                  expectationFailure ("now agree: remove " ++ f ++ " from " ++ disagreePath)
              _ -> expectationFailure "no result"
  where
    isAnswer v = case v of
      VAnswer _ _ -> True
      VLint -> True
      VLoad -> True
      VNoAnswer _ -> False

runAll :: Int -> [Backend] -> [(FilePath, Expect)] -> IO (Map.Map (FilePath, Backend) CaseResult)
runAll secs backends scored = do
  rs <- parallelMapIO 0 (\(b, (f, e)) -> runCase secs b f e) [ (b, fe) | b <- backends, fe <- scored ]
  return (Map.fromList [ ((crFile r, crBackend r), r) | r <- rs ])

runAgreement :: Int -> [FilePath] -> IO (Map.Map (FilePath, Backend) AgreeView)
runAgreement secs afiles = do
  vs <- parallelMapIO 0 (\(b, f) -> (,) (f, b) . agreeView <$> observe b secs [] True [] f)
                        [ (b, f) | f <- afiles, b <- [BZ3, BCVC5] ]
  return (Map.fromList vs)
