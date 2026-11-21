// SPDX-License-Identifier: MIT

pragma solidity ^0.8.20;

import {ERC721} from "openzeppelin-contracts/contracts/token/ERC721/ERC721.sol";
import {ERC2981} from "openzeppelin-contracts/contracts/token/common/ERC2981.sol";
import {Ownable} from "openzeppelin-contracts/contracts/access/Ownable.sol";
import {Ownable2Step} from "openzeppelin-contracts/contracts/access/Ownable2Step.sol";
import {MerkleProof} from "openzeppelin-contracts/contracts/utils/cryptography/MerkleProof.sol";
import {ReentrancyGuard} from "openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol";
import {Pausable} from "openzeppelin-contracts/contracts/utils/Pausable.sol";
import {Strings} from "openzeppelin-contracts/contracts/utils/Strings.sol";

/// @title  Pixel Pioneers — ERC-721 NFT Drop
/// @notice Supports whitelist presale (Merkle proofs), public sale with per-wallet cap,
///         delayed reveal, ERC-2981 royalties, batch minting, pausable, refund for overpayment,
///         two-step ownership, one-way metadata freeze and ERC-4906 metadata update events.
contract PixelPioneers is ERC721, ERC2981, Ownable2Step, ReentrancyGuard, Pausable {
    using Strings for uint256;

    // =========================================================
    //  ERRORS
    // =========================================================
    error PixelPioneers__MaxSupplyReached();
    error PixelPioneers__InsufficientPayment();
    error PixelPioneers__PresaleNotActive();
    error PixelPioneers__PublicSaleNotActive();
    error PixelPioneers__InvalidMerkleProof();
    error PixelPioneers__AlreadyMintedPresale();
    error PixelPioneers__WithdrawFailed();
    error PixelPioneers__TokenDoesNotExist();
    error PixelPioneers__PublicMintLimitExceeded();
    error PixelPioneers__InvalidBatchAmount();
    error PixelPioneers__RefundFailed();
    error PixelPioneers__MetadataFrozen();
    error PixelPioneers__NotRevealedYet();
    error PixelPioneers__RoyaltyTooHigh();
    error PixelPioneers__RenounceDisabled();

    // =========================================================
    //  CONSTANTS & IMMUTABLES
    // =========================================================
    uint256 public constant MAX_SUPPLY = 1000;
    /// @notice Maximum NFTs a single wallet can mint during the public sale (per-wallet cap).
    uint256 public constant MAX_PUBLIC_MINT_PER_WALLET = 5;
    /// @notice Royalty hard cap: 1000 bps = 10%.
    uint96 public constant MAX_ROYALTY_BPS = 1000;

    uint256 public immutable i_mintPrice;

    // =========================================================
    //  STATE VARIABLES
    // =========================================================
    /// @dev Starts at 1 — token IDs are 1-based to avoid the zero-ID ambiguity.
    uint256 private s_tokenCounter;

    string private s_baseTokenURI;
    string private s_notRevealedURI;
    bool public s_revealed;

    // Whitelist & Sale Controls
    bytes32 private s_merkleRoot;
    bool public s_presaleActive;
    bool public s_publicSaleActive;
    bool public s_metadataFrozen;

    /// @dev Presale: one mint per address.
    mapping(address => bool) private s_hasMintedPresale;

    /// @dev Public sale: tracks how many tokens each wallet has minted.
    mapping(address => uint256) private s_publicMintCount;

    // =========================================================
    //  EVENTS
    // =========================================================
    event NFTMinted(address indexed minter, uint256 indexed tokenId);
    event BatchMinted(address indexed minter, uint256 startTokenId, uint256 amount);
    event SaleStateUpdated(bool presaleActive, bool publicSaleActive);
    event MerkleRootUpdated(bytes32 indexed newMerkleRoot);
    event RevealStateUpdated(bool isRevealed);
    event MetadataFrozen();

    /// @dev ERC-4906 (declared here, interface id advertised in supportsInterface).
    event MetadataUpdate(uint256 _tokenId);
    event BatchMetadataUpdate(uint256 _fromTokenId, uint256 _toTokenId);

    // =========================================================
    //  MODIFIERS
    // =========================================================
    modifier whenMetadataMutable() {
        if (s_metadataFrozen) revert PixelPioneers__MetadataFrozen();
        _;
    }

    // =========================================================
    //  CONSTRUCTOR
    // =========================================================
    constructor(
        string memory baseURI,
        string memory notRevealedURI,
        uint256 mintPrice,
        address royaltyReceiver,
        uint96 royaltyFeeNumerator // 500 = 5%
    ) ERC721("Pixel Pioneers", "PXP") Ownable(msg.sender) {
        if (royaltyFeeNumerator > MAX_ROYALTY_BPS) revert PixelPioneers__RoyaltyTooHigh();

        s_baseTokenURI = baseURI;
        s_notRevealedURI = notRevealedURI;
        i_mintPrice = mintPrice;
        s_tokenCounter = 1; // token IDs start at 1
        s_revealed = false;

        // Set default royalty (e.g. 5% to the creator)
        _setDefaultRoyalty(royaltyReceiver, royaltyFeeNumerator);
    }

    // =========================================================
    //  MINT FUNCTIONS
    // =========================================================

    /// @notice Presale mint — requires a valid Merkle proof and an active presale.
    ///         One mint per whitelisted address. Refunds any overpayment.
    function whitelistMint(bytes32[] calldata proof) external payable nonReentrant whenNotPaused {
        // 1. CHECKS
        if (!s_presaleActive) revert PixelPioneers__PresaleNotActive();
        if (s_hasMintedPresale[msg.sender]) revert PixelPioneers__AlreadyMintedPresale();
        if (msg.value < i_mintPrice) revert PixelPioneers__InsufficientPayment();

        bytes32 leaf = keccak256(bytes.concat(keccak256(abi.encode(msg.sender))));
        if (!MerkleProof.verify(proof, s_merkleRoot, leaf)) revert PixelPioneers__InvalidMerkleProof();

        if (s_tokenCounter > MAX_SUPPLY) revert PixelPioneers__MaxSupplyReached();

        // 2. EFFECTS
        s_hasMintedPresale[msg.sender] = true;
        uint256 newTokenId = s_tokenCounter;
        unchecked {
            s_tokenCounter++;
        }

        emit NFTMinted(msg.sender, newTokenId);

        // 3. INTERACTIONS
        _safeMint(msg.sender, newTokenId);

        // Refund overpayment
        uint256 overpayment = msg.value - i_mintPrice;
        if (overpayment > 0) {
            (bool refunded,) = payable(msg.sender).call{value: overpayment}("");
            if (!refunded) revert PixelPioneers__RefundFailed();
        }
    }

    /// @notice Public mint — one token per call, respects per-wallet cap.
    ///         Refunds any overpayment.
    function publicMint() external payable nonReentrant whenNotPaused {
        // 1. CHECKS
        if (!s_publicSaleActive) revert PixelPioneers__PublicSaleNotActive();
        if (s_tokenCounter > MAX_SUPPLY) revert PixelPioneers__MaxSupplyReached();
        if (msg.value < i_mintPrice) revert PixelPioneers__InsufficientPayment();
        if (s_publicMintCount[msg.sender] >= MAX_PUBLIC_MINT_PER_WALLET) {
            revert PixelPioneers__PublicMintLimitExceeded();
        }

        // 2. EFFECTS
        uint256 newTokenId = s_tokenCounter;
        unchecked {
            s_tokenCounter++;
            s_publicMintCount[msg.sender]++;
        }

        emit NFTMinted(msg.sender, newTokenId);

        // 3. INTERACTIONS
        _safeMint(msg.sender, newTokenId);

        // Refund overpayment
        uint256 overpayment = msg.value - i_mintPrice;
        if (overpayment > 0) {
            (bool refunded,) = payable(msg.sender).call{value: overpayment}("");
            if (!refunded) revert PixelPioneers__RefundFailed();
        }
    }

    /// @notice Batch public mint — mint `amount` tokens in one transaction.
    ///         Total cost = `i_mintPrice * amount`. Refunds overpayment.
    ///         Still respects the per-wallet cap and supply cap.
    /// @param amount Number of tokens to mint (must be >= 1 and <= MAX_PUBLIC_MINT_PER_WALLET).
    function batchMint(uint256 amount) external payable nonReentrant whenNotPaused {
        // 1. CHECKS
        if (!s_publicSaleActive) revert PixelPioneers__PublicSaleNotActive();
        if (amount == 0 || amount > MAX_PUBLIC_MINT_PER_WALLET) revert PixelPioneers__InvalidBatchAmount();

        uint256 totalCost = i_mintPrice * amount;
        if (msg.value < totalCost) revert PixelPioneers__InsufficientPayment();

        uint256 newCount = s_publicMintCount[msg.sender] + amount;
        if (newCount > MAX_PUBLIC_MINT_PER_WALLET) revert PixelPioneers__PublicMintLimitExceeded();

        // Check supply for the whole batch upfront
        uint256 startTokenId = s_tokenCounter;
        if (startTokenId + amount - 1 > MAX_SUPPLY) revert PixelPioneers__MaxSupplyReached();

        // 2. EFFECTS
        unchecked {
            s_tokenCounter += amount;
            s_publicMintCount[msg.sender] = newCount;
        }

        emit BatchMinted(msg.sender, startTokenId, amount);

        // 3. INTERACTIONS
        for (uint256 i = 0; i < amount;) {
            _safeMint(msg.sender, startTokenId + i);
            unchecked {
                i++;
            }
        }

        // Refund overpayment
        uint256 overpayment = msg.value - totalCost;
        if (overpayment > 0) {
            (bool refunded,) = payable(msg.sender).call{value: overpayment}("");
            if (!refunded) revert PixelPioneers__RefundFailed();
        }
    }

    // =========================================================
    //  OWNER FUNCTIONS
    // =========================================================

    /// @notice Permanently locks metadata. Only possible AFTER reveal, so the
    ///         collection can never be frozen in the hidden / placeholder state.
    function freezeMetadata() external onlyOwner whenMetadataMutable {
        if (!s_revealed) revert PixelPioneers__NotRevealedYet();
        s_metadataFrozen = true;
        emit MetadataFrozen();
    }

    function setRevealed(bool revealed) external whenMetadataMutable onlyOwner {
        s_revealed = revealed;
        emit RevealStateUpdated(revealed);
        emit BatchMetadataUpdate(1, MAX_SUPPLY);
    }

    function setNotRevealedURI(string memory notRevealedURI) external whenMetadataMutable onlyOwner {
        s_notRevealedURI = notRevealedURI;
        emit BatchMetadataUpdate(1, MAX_SUPPLY);
    }

    /// @notice Update the base URI (used after reveal).
    function setBaseURI(string memory newBaseURI) external whenMetadataMutable onlyOwner {
        s_baseTokenURI = newBaseURI;
        emit BatchMetadataUpdate(1, MAX_SUPPLY);
    }

    function setDefaultRoyalty(address receiver, uint96 feeNumerator) external onlyOwner {
        if (feeNumerator > MAX_ROYALTY_BPS) revert PixelPioneers__RoyaltyTooHigh();
        _setDefaultRoyalty(receiver, feeNumerator);
    }

    // function setMerkleRoot(bytes32 newMerkleRoot) external onlyOwner {
    //     s_merkleRoot = newMerkleRoot;
    //     emit MerkleRootUpdated(newMerkleRoot);
    // }

    function setMerkleRoot(bytes32 newMerkleRoot) external onlyOwner {
        // forge-lint: disable-next-line(missing-events-access-control)
        s_merkleRoot = newMerkleRoot;
        emit MerkleRootUpdated(newMerkleRoot);
    }

    function setSaleStates(bool presaleActive, bool publicSaleActive) external onlyOwner {
        s_presaleActive = presaleActive;
        s_publicSaleActive = publicSaleActive;
        emit SaleStateUpdated(presaleActive, publicSaleActive);
    }

    /// @notice Pause all minting functions.
    function pause() external onlyOwner {
        _pause();
    }

    /// @notice Unpause all minting functions.
    function unpause() external onlyOwner {
        _unpause();
    }

    /// @notice Pull-withdraw accumulated ETH to the owner.
    function withdraw() external nonReentrant onlyOwner {
        uint256 balance = address(this).balance;
        (bool success,) = payable(owner()).call{value: balance}("");
        if (!success) revert PixelPioneers__WithdrawFailed();
    }

    /// @dev Disabled: renouncing would lock withdraw/reveal/sale controls forever.
    function renounceOwnership() public pure override {
        revert PixelPioneers__RenounceDisabled();
    }

    // =========================================================
    //  VIEW FUNCTIONS
    // =========================================================

    /// @notice Returns the metadata URI for a given token ID.
    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        if (_ownerOf(tokenId) == address(0)) revert PixelPioneers__TokenDoesNotExist();

        if (!s_revealed) return s_notRevealedURI;

        return string.concat(s_baseTokenURI, tokenId.toString(), ".json");
    }

    /// @notice Total tokens minted so far (ERC-721 convention).
    function totalSupply() external view returns (uint256) {
        // s_tokenCounter starts at 1, so minted count = s_tokenCounter - 1
        return s_tokenCounter - 1;
    }

    /// @notice Raw internal counter — next token ID to be issued.
    function getTokenCounter() external view returns (uint256) {
        return s_tokenCounter;
    }

    function getMerkleRoot() external view returns (bytes32) {
        return s_merkleRoot;
    }

    function hasMintedPresale(address minter) external view returns (bool) {
        return s_hasMintedPresale[minter];
    }

    /// @notice Returns how many tokens `minter` has minted in the public sale.
    function getPublicMintCount(address minter) external view returns (uint256) {
        return s_publicMintCount[minter];
    }

    // =========================================================
    //  INTERFACE OVERRIDE
    // =========================================================

    /// @dev Required because both ERC721 and ERC2981 implement IERC165.
    ///      Also advertises ERC-4906 (0x49064906).
    function supportsInterface(bytes4 interfaceId) public view override(ERC721, ERC2981) returns (bool) {
        return interfaceId == bytes4(0x49064906) || super.supportsInterface(interfaceId);
    }
}
