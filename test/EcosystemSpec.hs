module EcosystemSpec (spec) where

import Test.Hspec
import Data.List (isInfixOf, isPrefixOf)
import OntoLogic
import Loader (loadRegistryWithImports)

-- `Right reg <-` in a do block trips -Wincomplete-uni-patterns under -Werror.
loadEcosystem :: IO Registry
loadEcosystem = do
    loaded <- loadRegistryWithImports "ontologic-lib/ecosystem.logic"
    case loaded of
        Left err  -> error ("could not load ecosystem.logic: " ++ err)
        Right reg -> return reg

spec :: Spec
spec = describe "ecosystem.logic models symbols as data (#35)" $ do
    it "declares only the class layer" $ do
        reg <- loadEcosystem
        let own = [ c | (c, _) <- concepts reg, "sys:" `isPrefixOf` c ]
        length own `shouldSatisfy` (< 20)

    it "keeps a relation for symbol provenance" $ do
        reg <- loadEcosystem
        map relName (relations reg) `shouldContain` ["sys:definedIn"]

    it "has one instance per symbol in the data file, with a repository" $ do
        ttl <- readFile "ontologic-lib/data/ecosystem_symbols.ttl"
        let symbols = length (filter ("a sys:CodeSymbol" `isInfixOf`) (lines ttl))
            provenance = length (filter ("sys:definedIn" `isInfixOf`) (lines ttl))
        symbols `shouldSatisfy` (> 0)
        provenance `shouldBe` symbols

    it "reports the same count in the file header as it contains" $ do
        ttl <- readFile "ontologic-lib/data/ecosystem_symbols.ttl"
        let symbols = length (filter ("a sys:CodeSymbol" `isInfixOf`) (lines ttl))
            header = [ w | l <- lines ttl, "# symbols:" `isPrefixOf` l
                         , w <- words l, not (null w), all (`elem` "0123456789") w ]
        header `shouldBe` [show symbols]
