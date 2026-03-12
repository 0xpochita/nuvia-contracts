// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.30;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {Ownable2Step, Ownable} from "@openzeppelin/contracts/access/Ownable2Step.sol";

/// @title MockcbBTC
/// @notice Mock cbBTC token (8 decimals) with transfer restrictions for testnet
/// @dev Only authorized addresses (nuviaVault, coreContract, feeTreasury) can transfer
contract MockcbBTC is ERC20, Ownable2Step {
    uint8 private constant DECIMALS = 8;

    address public nuviaVault;
    address public coreContract;
    address public feeTreasury;

    /*//////////////////////////////////////////////////////////////
                                ERRORS
    //////////////////////////////////////////////////////////////*/

    error TransferNotAuthorized();
    error NotNuviaVault();
    error ZeroAddress();

    /*//////////////////////////////////////////////////////////////
                                EVENTS
    //////////////////////////////////////////////////////////////*/

    event NuviaVaultUpdated(address indexed newVault);
    event CoreContractUpdated(address indexed newCoreContract);
    event FeeTreasuryUpdated(address indexed newFeeTreasury);

    /*//////////////////////////////////////////////////////////////
                            CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    constructor() ERC20("MockcbBTC", "cbBTC") Ownable(msg.sender) {}

    /*//////////////////////////////////////////////////////////////
                            MODIFIERS
    //////////////////////////////////////////////////////////////*/

    modifier onlyNuviaVault() {
        if (msg.sender != nuviaVault) revert NotNuviaVault();
        _;
    }

    /*//////////////////////////////////////////////////////////////
                            VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    function decimals() public pure override returns (uint8) {
        return DECIMALS;
    }

    /*//////////////////////////////////////////////////////////////
                            CORE FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    function mint(address to, uint256 amount) external onlyNuviaVault {
        _mint(to, amount);
    }

    function burn(address from, uint256 amount) external onlyNuviaVault {
        _burn(from, amount);
    }

    function claim(address to, uint256 amount) external onlyOwner {
        _mint(to, amount);
    }

    /*//////////////////////////////////////////////////////////////
                            ADMIN SETTERS
    //////////////////////////////////////////////////////////////*/

    function setNuviaVault(address vault) external onlyOwner {
        if (vault == address(0)) revert ZeroAddress();
        nuviaVault = vault;
        emit NuviaVaultUpdated(vault);
    }

    function setCoreContract(address _coreContract) external onlyOwner {
        if (_coreContract == address(0)) revert ZeroAddress();
        coreContract = _coreContract;
        emit CoreContractUpdated(_coreContract);
    }

    function setFeeTreasury(address _feeTreasury) external onlyOwner {
        if (_feeTreasury == address(0)) revert ZeroAddress();
        feeTreasury = _feeTreasury;
        emit FeeTreasuryUpdated(_feeTreasury);
    }

    /*//////////////////////////////////////////////////////////////
                        TRANSFER RESTRICTION
    //////////////////////////////////////////////////////////////*/

    function _update(address from, address to, uint256 amount) internal override {
        // Allow mint (from == address(0)) and burn (to == address(0))
        if (from == address(0) || to == address(0)) {
            super._update(from, to, amount);
            return;
        }

        bool isFromAuthorized = from == coreContract || from == nuviaVault || from == feeTreasury;
        bool isToAuthorized   = to == coreContract   || to == nuviaVault   || to == feeTreasury;

        if (!isFromAuthorized || !isToAuthorized) revert TransferNotAuthorized();

        super._update(from, to, amount);
    }
}
