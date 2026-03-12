// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.30;

import {BaseStrategy} from "./BaseStrategy.sol";
import {IERC20} from "@openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";

/// @title ILendingPool
/// @notice Interface for lending pools (Aave-like, Compound-like)
interface ILendingPool {
    function supply(address asset, uint256 amount, address onBehalfOf, uint16 referralCode) external;
    function withdraw(address asset, uint256 amount, address to) external returns (uint256);
    function getReserveData(address asset) external view returns (uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint40);
}

/// @title IRewardToken
/// @notice Interface for reward/interest-bearing tokens (aTokens, cTokens)
interface IRewardToken is IERC20 {}

/// @title LendingStrategy
/// @notice Strategy for supplying assets to lending protocols (Moonwell, Euler Finance, etc.)
/// @dev Earns yield through lending APY. Interest accrues via aToken balance growth.
contract LendingStrategy is BaseStrategy {
    using SafeERC20 for IERC20;
    using SafeERC20 for IRewardToken;

    /*//////////////////////////////////////////////////////////////
                            STATE VARIABLES
    //////////////////////////////////////////////////////////////*/

    /// @notice The lending pool contract
    ILendingPool public immutable LENDING_POOL;

    /// @notice The interest-bearing token received (aToken, cToken, etc.)
    IRewardToken public immutable REWARD_TOKEN;

    /// @notice Protocol name
    string public protocolName;

    /// @notice Estimated APY in basis points
    uint256 public estimatedApyBps;

    /// @notice Risk level (0=Low, 1=Medium, 2=High)
    uint8 public strategyRiskLevel;

    /// @notice Tracks the principal deposited (used to calculate harvest profit)
    /// @dev Track deposited amount to compute real profit on harvest
    uint256 public principalDeposited;

    /*//////////////////////////////////////////////////////////////
                            ERRORS
    //////////////////////////////////////////////////////////////*/

    error InvalidRiskLevel();

    /*//////////////////////////////////////////////////////////////
                            CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    /// @notice Initializes the lending strategy
    /// @param _vault Address of the vault
    /// @param _want Address of the underlying asset (e.g., USDC)
    /// @param _keeper Address of the keeper
    /// @param _lendingPool Address of the lending pool
    /// @param _rewardToken Address of the reward token (aToken/cToken)
    /// @param _protocolName Name of the protocol (e.g., "Moonwell")
    /// @param _estimatedApy Estimated APY in basis points (e.g., 434 for 4.34%)
    /// @param _riskLevel Risk level (0=Low, 1=Medium, 2=High)
    constructor(
        address _vault,
        address _want,
        address _keeper,
        address _lendingPool,
        address _rewardToken,
        string memory _protocolName,
        uint256 _estimatedApy,
        uint8 _riskLevel
    ) BaseStrategy(_vault, _want, _keeper, string(abi.encodePacked("Supply ", _protocolName))) {
        if (_lendingPool == address(0) || _rewardToken == address(0)) revert ZeroAddress();
        if (_riskLevel > 2) revert InvalidRiskLevel();

        LENDING_POOL      = ILendingPool(_lendingPool);
        REWARD_TOKEN      = IRewardToken(_rewardToken);
        protocolName      = _protocolName;
        estimatedApyBps   = _estimatedApy;
        strategyRiskLevel = _riskLevel;

        // Approve lending pool to spend want tokens (max once in constructor is acceptable
        // here because LENDING_POOL is an immutable trusted address set at deploy time)
        WANT.forceApprove(_lendingPool, type(uint256).max);
    }

    /*//////////////////////////////////////////////////////////////
                        STRATEGY INFO (VIEW)
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc BaseStrategy
    function estimatedApy() external view override returns (uint256) {
        return estimatedApyBps;
    }

    /// @inheritdoc BaseStrategy
    function riskLevel() external view override returns (uint8) {
        return strategyRiskLevel;
    }

    /// @inheritdoc BaseStrategy
    /// @dev aToken balance equals the claimable underlying (principal + interest)
    function balanceOfPool() public view override returns (uint256) {
        return REWARD_TOKEN.balanceOf(address(this));
    }

    /*//////////////////////////////////////////////////////////////
                        INTERNAL OVERRIDES
    //////////////////////////////////////////////////////////////*/

    /// @notice Deposits assets into the lending pool
    function _deposit(uint256 amount) internal override {
        if (amount == 0) return;
        // Track principal so harvest can compute real profit
        principalDeposited += amount;
        LENDING_POOL.supply(address(WANT), amount, address(this), 0);
    }

    /// @notice Withdraws assets from the lending pool
    /// @return withdrawn Actual amount received back
    function _withdraw(uint256 amount) internal override returns (uint256 withdrawn) {
        if (amount == 0) return 0;

        uint256 balanceBefore = WANT.balanceOf(address(this));

        uint256 toWithdraw = amount == type(uint256).max ? type(uint256).max : amount;
        LENDING_POOL.withdraw(address(WANT), toWithdraw, address(this));

        withdrawn = WANT.balanceOf(address(this)) - balanceBefore;

        // Reduce tracked principal proportionally
        if (principalDeposited > 0) {
            uint256 reduction = withdrawn < principalDeposited ? withdrawn : principalDeposited;
            principalDeposited -= reduction;
        }
    }

    /// @notice Harvests accrued interest by comparing aToken balance vs principal.
    ///         Withdraws only the interest portion, leaving principal in the pool.
    /// @return profit Interest earned since last harvest
    function _harvest() internal override returns (uint256 profit) {
        uint256 currentBalance = REWARD_TOKEN.balanceOf(address(this));

        // Profit = aToken balance (principal + interest) minus tracked principal
        if (currentBalance <= principalDeposited) return 0;

        profit = currentBalance - principalDeposited;

        // Withdraw only the interest portion from the pool
        uint256 balanceBefore = WANT.balanceOf(address(this));
        LENDING_POOL.withdraw(address(WANT), profit, address(this));
        uint256 actualProfit = WANT.balanceOf(address(this)) - balanceBefore;

        // principalDeposited does not change — only interest was withdrawn
        return actualProfit;
    }

    /// @notice Emergency withdraw all funds
    function _emergencyWithdraw() internal override {
        uint256 balance = REWARD_TOKEN.balanceOf(address(this));
        if (balance > 0) {
            LENDING_POOL.withdraw(address(WANT), type(uint256).max, address(this));
            principalDeposited = 0;
        }
    }

    /*//////////////////////////////////////////////////////////////
                            EVENTS
    //////////////////////////////////////////////////////////////*/

    event ApyUpdated(uint256 newApy);
    event RiskLevelUpdated(uint8 newRiskLevel);

    /*//////////////////////////////////////////////////////////////
                        ADMIN FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /// @notice Updates the estimated APY
    function updateApy(uint256 newApy) external onlyVault {
        estimatedApyBps = newApy;
        emit ApyUpdated(newApy);
    }

    /// @notice Updates the risk level
    function updateRiskLevel(uint8 newRiskLevel) external onlyVault {
        if (newRiskLevel > 2) revert InvalidRiskLevel();
        strategyRiskLevel = newRiskLevel;
        emit RiskLevelUpdated(newRiskLevel);
    }
}
