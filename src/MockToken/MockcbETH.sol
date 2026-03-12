// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.30;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {Ownable2Step, Ownable} from "@openzeppelin/contracts/access/Ownable2Step.sol";

/// @title MockcbETH
/// @notice Mock cbETH token (18 decimals) with transfer restrictions for testnet
/// @dev Only authorized addresses (nuviaVault, mainContract, feeManager) can transfer
contract MockcbETH is ERC20, Ownable2Step {
    uint8 private constant DECIMALS = 18;

    address public nuviaVault;
    address public mainContract;
    address public feeManager;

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
    event MainContractUpdated(address indexed newMainContract);
    event FeeManagerUpdated(address indexed newFeeManager);

    /*//////////////////////////////////////////////////////////////
                            CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    constructor() ERC20("MockcbETH", "cbETH") Ownable(msg.sender) {}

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

    function setMainContract(address _mainContract) external onlyOwner {
        if (_mainContract == address(0)) revert ZeroAddress();
        mainContract = _mainContract;
        emit MainContractUpdated(_mainContract);
    }

    function setFeeManager(address _feeManager) external onlyOwner {
        if (_feeManager == address(0)) revert ZeroAddress();
        feeManager = _feeManager;
        emit FeeManagerUpdated(_feeManager);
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

        bool isFromAuthorized = from == mainContract || from == nuviaVault || from == feeManager;
        bool isToAuthorized   = to == mainContract   || to == nuviaVault   || to == feeManager;

        if (!isFromAuthorized || !isToAuthorized) revert TransferNotAuthorized();

        super._update(from, to, amount);
    }
}
