-include .env

.PHONY: all clean build test test-unit test-integration coverage snapshot format anvil install update deploy deploy-sepolia enable-sale mint reveal cast-set-root cast-presale cast-public cast-reveal cast-supply help

# Latest Sepolia deployment: update after every redeployment
SEPOLIA_CONTRACT := 0xcfc63742ce0940ca31330fd39F0f2080F1B80b7A
DEPLOYER_ADDRESS := 0xadeBd71604AC927D0ca67BDd99a3f9127192aeC9

# Public, well-known Anvil test key: it never holds real funds
DEFAULT_ANVIL_KEY := 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80

ANVIL_ARGS := --rpc-url http://127.0.0.1:8545 --private-key $(DEFAULT_ANVIL_KEY) --broadcast

# Sepolia signer: encrypted keystore created with `cast wallet import deployer --interactive`
SEPOLIA_SIGNER := --rpc-url $(SEPOLIA_RPC_URL) --account deployer

help:
	@echo "Pixel Pioneers - available commands:"
	@echo "  make install                 Install dependencies (pinned versions)"
	@echo "  make build                   Compile contracts"
	@echo "  make test                    Run all tests"
	@echo "  make test-unit               Run unit tests only"
	@echo "  make test-integration        Run integration tests only"
	@echo "  make coverage                Coverage for src/ only"
	@echo "  make snapshot                Gas snapshot"
	@echo "  make anvil                   Start local Anvil node"
	@echo "  make deploy                  Deploy to local Anvil"
	@echo "  make enable-sale             (Anvil) enable public sale on latest deployment"
	@echo "  make mint                    (Anvil) public mint on latest deployment"
	@echo "  make reveal                  (Anvil) reveal collection on latest deployment"
	@echo "  make deploy-sepolia          Deploy + verify on Sepolia (keystore)"
	@echo "  make cast-set-root ROOT=0x.. Set the Merkle root on Sepolia"
	@echo "  make cast-presale            Open presale on Sepolia"
	@echo "  make cast-public             Open public sale on Sepolia"
	@echo "  make cast-reveal             Reveal collection on Sepolia"
	@echo "  make cast-supply             Read totalSupply on Sepolia"

all: clean install build test

clean:
	forge clean

install:
	forge install cyfrin/foundry-devops@0.4.0 --no-commit
	forge install foundry-rs/forge-std@v1.16.2 --no-commit
	forge install openzeppelin/openzeppelin-contracts@v5.7.0 --no-commit

update:
	forge update

build:
	forge build

test:
	forge test -vvv

test-unit:
	forge test --match-path "test/unit/*" -vvv

test-integration:
	forge test --match-path "test/integration/*" -vvv

coverage:
	forge coverage --no-match-coverage "(script|test|lib)" --report summary

snapshot:
	forge snapshot

format:
	forge fmt

anvil:
	anvil -m 'test test test test test test test test test test test junk' --steps-tracing --block-time 1

# -----------------------------
# Local (Anvil)
# -----------------------------
deploy:
	@forge script script/DeployPixelPioneers.s.sol:DeployPixelPioneers $(ANVIL_ARGS)

enable-sale:
	@forge script script/Interactions.s.sol:EnablePublicSale $(ANVIL_ARGS)

mint:
	@forge script script/Interactions.s.sol:MintNFT $(ANVIL_ARGS)

reveal:
	@forge script script/Interactions.s.sol:RevealCollection $(ANVIL_ARGS)

# -----------------------------
# Sepolia (encrypted keystore, no private key in .env)
# -----------------------------
deploy-sepolia:
	@forge script script/DeployPixelPioneers.s.sol:DeployPixelPioneers \
		$(SEPOLIA_SIGNER) \
		--sender $(DEPLOYER_ADDRESS) \
		--broadcast \
		--verify \
		--etherscan-api-key $(ETHERSCAN_API_KEY) \
		--gas-estimate-multiplier 200 \
		-vvv

# Usage: make cast-set-root ROOT=0x...
cast-set-root:
	@test -n "$(ROOT)" || (echo "Usage: make cast-set-root ROOT=0x..." && exit 1)
	cast send $(SEPOLIA_CONTRACT) "setMerkleRoot(bytes32)" $(ROOT) $(SEPOLIA_SIGNER)

cast-presale:
	cast send $(SEPOLIA_CONTRACT) "setSaleStates(bool,bool)" true false $(SEPOLIA_SIGNER)

cast-public:
	cast send $(SEPOLIA_CONTRACT) "setSaleStates(bool,bool)" false true $(SEPOLIA_SIGNER)

cast-reveal:
	cast send $(SEPOLIA_CONTRACT) "setRevealed(bool)" true $(SEPOLIA_SIGNER)

cast-supply:
	cast call $(SEPOLIA_CONTRACT) "totalSupply()(uint256)" --rpc-url $(SEPOLIA_RPC_URL)