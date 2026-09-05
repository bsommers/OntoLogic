module MainSpec (spec) where

import Test.Hspec
import System.Process (readProcessWithExitCode)
import System.Exit (ExitCode(..))
import System.Directory (removeDirectoryRecursive, doesFileExist, createDirectoryIfMissing)
import System.FilePath ((</>))

spec :: Spec
spec = do
  describe "CLI Driver (ontologic-exe)" $ do
    it "prints help when --help flag is passed" $ do
      (exitCode, stdout, _) <- readProcessWithExitCode "stack" ["exec", "ontologic-exe", "--", "--help"] ""
      exitCode `shouldBe` ExitSuccess
      stdout `shouldContain` "Usage:"
      stdout `shouldContain` "--input"
      stdout `shouldContain` "--target"

    it "runs -t lint successfully without -o flag" $ do
      (exitCode, stdout, _) <- readProcessWithExitCode "stack" ["exec", "ontologic-exe", "--", "-i", "logic/fleet.logic", "-t", "lint"] ""
      exitCode `shouldBe` ExitSuccess
      stdout `shouldContain` "Logic Validated successfully"

    it "fails with exit code 1 when target requires output but -o is missing" $ do
      (exitCode, stdout, _) <- readProcessWithExitCode "stack" ["exec", "ontologic-exe", "--", "-i", "logic/fleet.logic", "-t", "java"] ""
      exitCode `shouldBe` ExitFailure 1
      stdout `shouldContain` "Error: --output is required for target: java"

    it "generates expected Python models in output directory" $ do
      let outDir = "/tmp/cli_test_py"
      createDirectoryIfMissing True outDir
      (exitCode, stdout, _) <- readProcessWithExitCode "stack" ["exec", "ontologic-exe", "--", "-i", "logic/fleet.logic", "-t", "python", "-o", outDir] ""
      exitCode `shouldBe` ExitSuccess
      stdout `shouldContain` "Generated Python models"
      exists <- doesFileExist (outDir </> "models.py")
      exists `shouldBe` True
      removeDirectoryRecursive outDir
