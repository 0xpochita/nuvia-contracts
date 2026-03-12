// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.30;

import {IERC20} from "@openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol";
import {Pausable} from "@openzeppelin-contracts/contracts/utils/Pausable.sol";
import {IStrategy} from "../interfaces/IStrategy.sol";

/// @title BaseStrategy
/// @notice Abstract base contract for all strategies
/// @dev Implements common functionality for all strategies following industry standards
abstract contract BaseStrategy is IStrategy, ReentrancyGuard, Pausable {
    using SafeERC20 for IERC20;

    /*//////////////////////////////////////////////////////////////
                            STATE VARIABLES
    //////////////////////////////////////////////////////////////*/

    /// @notice The underlying asset token
    IERC20 public immutable WANT;

    /// @notice The vault that owns this strategy
    address public immutable VAULT;

    /// @notice The keeper address (can harvest)
    address public keeper;

    /// @notice Strategy name
    string public strategyName;

    /// @notice Last harvest timestamp
    uint256 public lastHarvest;

    /// @notice Total harvested profit
    uint256 public totalHarvested;

    /*//////////////////////////////////////////////////////////////
                                ERRORS
    //////////////////////////////////////////////////////////////*/

    error OnlyVault();
    error OnlyKeeper();
    error OnlyVaultOrKeeper();
    error ZeroAddress();
    error ZeroAmount();
    error InsufficientBalance();

    /*//////////////////////////////////////////////////////////////
                                EVENTS
    //////////////////////////////////////////////////////////////*/

    event KeeperUpdated(address indexed newKeeper);

    /*//////////////////////////////////////////////////////////////
                              MODIFIERS
    //////////////////////////////////////////////////////////////*/

    modifier onlyVault() {
        if (msg.sender != VAULT) revert OnlyVault();
        _;
    }

    modifier onlyKeeper() {
        if (msg.sender != keeper) revert OnlyKeeper();
        _;
    }

    modifier onlyVaultOrKeeper() {
        if (msg.sender != VAULT && msg.sender != keeper) revert OnlyVaultOrKeeper();
        _;
    }

    /*//////////////////////////////////////////////////////////////
                            CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    /// @notice Initializes the base strategy
    /// @param _vault Address of the vault
    /// @param _want Address of the underlying asset
    /// @param _keeper Address of the keeper
    /// @param _name Strategy name
    constructor(
        address _vault,
        address _want,
        address _keeper,
        string memory _name
    ) {
        // Validate all three addresses
        if (_vault == address(0) || _want == address(0) || _keeper == address(0)) revert ZeroAddress();

        VAULT = _vault;
        WANT = IERC20(_want);
        keeper = _keeper;
        strategyName = _name;
    }

    /*//////////////////////////////////////////////////////////////
                        STRATEGY INFO (VIEW)
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc IStrategy
    function asset() external view override returns (address) {
        return address(WANT);
    }

    /// @inheritdoc IStrategy
    function vault() external view override returns (address) {
        return VAULT;
    }

    /// @inheritdoc IStrategy
    function name() external view override returns (string memory) {
        return strategyName;
    }

    /// @inheritdoc IStrategy
    /// @dev Returns paused state, using isPaused() to avoid conflict with Pausable.paused()
    function isPaused() external view override returns (bool) {
        return paused();
    }

    /*//////////////////////////////////////////////////////////////
                        BALANCE FUNCTIONS (VIEW)
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc IStrategy
    function balanceOf() public view virtual override returns (uint256) {
        return balanceOfWant() + balanceOfPool();
    }

    /// @inheritdoc IStrategy
    function balanceOfWant() public view virtual override returns (uint256) {
        return WANT.balanceOf(address(this));
    }

    /// @inheritdoc IStrategy
    /// @dev Must be implemented by child contracts
    function balanceOfPool() public view virtual override returns (uint256);

    /// @inheritdoc IStrategy
    /// @dev Must be implemented by child contracts
    function estimatedApy() external view virtual override returns (uint256);

    /// @inheritdoc IStrategy
    /// @dev Must be implemented by child contracts
    function riskLevel() external view virtual override returns (uint8);

    /*//////////////////////////////////////////////////////////////
                        CORE STRATEGY FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc IStrategy
    function deposit(uint256 amount) external virtual override onlyVault whenNotPaused nonReentrant {
        if (amount == 0) revert ZeroAmount();

        // Transfer tokens from vault to strategy
        WANT.safeTransferFrom(VAULT, address(this), amount);

        // Deploy to underlying protocol
        _deposit(amount);

        emit Deposited(amount);
    }

    /// @inheritdoc IStrategy
    function withdraw(uint256 amount) external virtual override onlyVault nonReentrant returns (uint256) {
        if (amount == 0) revert ZeroAmount();

        uint256 balance = balanceOf();
        if (amount > balance) revert InsufficientBalance();

        // Withdraw from underlying protocol
        uint256 withdrawn = _withdraw(amount);

        // Transfer back to vault
        WANT.safeTransfer(VAULT, withdrawn);

        emit Withdrawn(withdrawn);
        return withdrawn;
    }

    /// @inheritdoc IStrategy
    function harvest() external virtual override onlyVaultOrKeeper nonReentrant returns (uint256) {
        if (paused()) return 0;

        // Harvest rewards and compound
        uint256 profit = _harvest();

        if (profit > 0) {
            totalHarvested += profit;
            lastHarvest = block.timestamp;
            emit Harvested(profit);
        }

        return profit;
    }

    /// @inheritdoc IStrategy
    function emergencyWithdraw() external virtual override onlyVault nonReentrant {
        _emergencyWithdraw();

        uint256 balance = balanceOfWant();
        if (balance > 0) {
            WANT.safeTransfer(VAULT, balance);
        }

        emit EmergencyWithdraw(balance);
    }

    /// @inheritdoc IStrategy
    /// @dev Added nonReentrant guard
    function retireStrategy() external virtual override onlyVault nonReentrant {
        _pause();

        // Withdraw all funds
        uint256 poolBalance = balanceOfPool();
        if (poolBalance > 0) {
            _withdraw(poolBalance);
        }

        // Send everything back to vault
        uint256 balance = balanceOfWant();
        if (balance > 0) {
            WANT.safeTransfer(VAULT, balance);
        }
    }

    /*//////////////////////////////////////////////////////////////
                        ADMIN FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc IStrategy
    function pause() external override onlyVault {
        _pause();
    }

    /// @inheritdoc IStrategy
    function unpause() external override onlyVault {
        _unpause();
    }

    /// @notice Updates the keeper address
    /// @param _keeper New keeper address
    function setKeeper(address _keeper) external onlyVault {
        if (_keeper == address(0)) revert ZeroAddress();
        keeper = _keeper;
        emit KeeperUpdated(_keeper);
    }

    /*//////////////////////////////////////////////////////////////
                    INTERNAL FUNCTIONS (TO OVERRIDE)
    //////////////////////////////////////////////////////////////*/

    /// @notice Deposits assets into the underlying protocol
    /// @param amount Amount to deposit
    /// @dev Must be implemented by child contracts
    function _deposit(uint256 amount) internal virtual;

    /// @notice Withdraws assets from the underlying protocol
    /// @param amount Amount to withdraw
    /// @return withdrawn Actual amount withdrawn
    /// @dev Must be implemented by child contracts
    function _withdraw(uint256 amount) internal virtual returns (uint256 withdrawn);

    /// @notice Harvests rewards and compounds
    /// @return profit Profit generated
    /// @dev Must be implemented by child contracts
    function _harvest() internal virtual returns (uint256 profit);

    /// @notice Emergency withdraw all funds (may incur losses)
    /// @dev Must be implemented by child contracts
    function _emergencyWithdraw() internal virtual;
}
