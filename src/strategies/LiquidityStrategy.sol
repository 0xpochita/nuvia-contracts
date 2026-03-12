// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.30;

import {BaseStrategy} from "./BaseStrategy.sol";
import {IERC20} from "@openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";

/// @title IRouter
/// @notice Interface for DEX routers (Uniswap V2-like)
interface IRouter {
    function addLiquidity(
        address tokenA,
        address tokenB,
        uint256 amountADesired,
        uint256 amountBDesired,
        uint256 amountAMin,
        uint256 amountBMin,
        address to,
        uint256 deadline
    ) external returns (uint256 amountA, uint256 amountB, uint256 liquidity);

    function removeLiquidity(
        address tokenA,
        address tokenB,
        uint256 liquidity,
        uint256 amountAMin,
        uint256 amountBMin,
        address to,
        uint256 deadline
    ) external returns (uint256 amountA, uint256 amountB);

    function swapExactTokensForTokens(
        uint256 amountIn,
        uint256 amountOutMin,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external returns (uint256[] memory amounts);

    /// @notice Get amounts out for a given input — used to calculate minOut
    function getAmountsOut(uint256 amountIn, address[] calldata path)
        external
        view
        returns (uint256[] memory amounts);
}

/// @title IPair
/// @notice Interface for DEX pairs
interface IPair is IERC20 {
    function token0() external view returns (address);
    function token1() external view returns (address);
    function getReserves() external view returns (uint112 reserve0, uint112 reserve1, uint32 blockTimestampLast);
}

/// @title IRewardsGauge
/// @notice Interface for liquidity mining rewards (like Curve/Aerodrome gauges)
interface IRewardsGauge {
    function deposit(uint256 amount) external;
    function withdraw(uint256 amount) external;
    function getReward(address account) external;
    function balanceOf(address account) external view returns (uint256);
}

/// @title LiquidityStrategy
/// @notice Strategy for providing liquidity to DEXes (Aerodrome, Uniswap, etc.)
/// @dev Earns yield through trading fees + liquidity mining rewards
contract LiquidityStrategy is BaseStrategy {
    using SafeERC20 for IERC20;

    /*//////////////////////////////////////////////////////////////
                            STATE VARIABLES
    //////////////////////////////////////////////////////////////*/

    /// @notice The DEX router
    IRouter public immutable ROUTER;

    /// @notice The LP token (pair)
    IPair public immutable LP_TOKEN;

    /// @notice The paired token (e.g., if want is USDC, pair could be WETH)
    IERC20 public immutable PAIRED_TOKEN;

    /// @notice The rewards gauge (for liquidity mining)
    IRewardsGauge public immutable REWARDS_GAUGE;

    /// @notice The reward token address
    IERC20 public immutable REWARD_TOKEN;

    /// @notice Protocol name
    string public protocolName;

    /// @notice Estimated APY in basis points
    uint256 public estimatedApyBps;

    /// @notice Risk level (0=Low, 1=Medium, 2=High)
    uint8 public strategyRiskLevel;

    /// @notice Slippage tolerance in basis points (1% = 100)
    uint256 public slippageBps = 100; // 1%

    /// @notice Swap deadline buffer in seconds
    uint256 public constant DEADLINE_BUFFER = 5 minutes;

    /// @notice Basis points divisor
    uint256 public constant BPS_DIVISOR = 10000;

    /*//////////////////////////////////////////////////////////////
                            ERRORS
    //////////////////////////////////////////////////////////////*/

    error InvalidRiskLevel();
    error InvalidSlippage();

    /*//////////////////////////////////////////////////////////////
                            CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    /// @notice Initializes the liquidity strategy
    constructor(
        address _vault,
        address _want,
        address _keeper,
        address _router,
        address _lpToken,
        address _pairedToken,
        address _rewardsGauge,
        address _rewardToken,
        string memory _protocolName,
        uint256 _estimatedApy,
        uint8 _riskLevel
    ) BaseStrategy(_vault, _want, _keeper, string(abi.encodePacked("Add Liquidity ", _protocolName))) {
        if (_router == address(0) || _lpToken == address(0) || _pairedToken == address(0)) revert ZeroAddress();
        if (_riskLevel > 2) revert InvalidRiskLevel();

        ROUTER        = IRouter(_router);
        LP_TOKEN      = IPair(_lpToken);
        PAIRED_TOKEN  = IERC20(_pairedToken);
        REWARDS_GAUGE = IRewardsGauge(_rewardsGauge);
        REWARD_TOKEN  = IERC20(_rewardToken);
        protocolName      = _protocolName;
        estimatedApyBps   = _estimatedApy;
        strategyRiskLevel = _riskLevel;

        // No infinite approvals in constructor.
        // Approvals are done just-in-time before each operation.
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
    function balanceOfPool() public view override returns (uint256) {
        if (address(REWARDS_GAUGE) == address(0)) {
            return LP_TOKEN.balanceOf(address(this));
        }
        return REWARDS_GAUGE.balanceOf(address(this));
    }

    /*//////////////////////////////////////////////////////////////
                        INTERNAL OVERRIDES
    //////////////////////////////////////////////////////////////*/

    /// @notice Deposits assets and adds liquidity
    function _deposit(uint256 amount) internal override {
        if (amount == 0) return;

        // Step 1: Swap half of want for paired token
        uint256 half = amount / 2;
        _swapWantForPaired(half);

        // Step 2: Add liquidity with slippage protection
        uint256 wantBalance  = WANT.balanceOf(address(this));
        uint256 pairedBalance = PAIRED_TOKEN.balanceOf(address(this));

        if (wantBalance > 0 && pairedBalance > 0) {
            uint256 minWant   = wantBalance - (wantBalance * slippageBps) / BPS_DIVISOR;
            uint256 minPaired = pairedBalance - (pairedBalance * slippageBps) / BPS_DIVISOR;

            // Just-in-time approval
            WANT.forceApprove(address(ROUTER), wantBalance);
            PAIRED_TOKEN.forceApprove(address(ROUTER), pairedBalance);

            ROUTER.addLiquidity(
                address(WANT),
                address(PAIRED_TOKEN),
                wantBalance,
                pairedBalance,
                minWant,
                minPaired,
                address(this),
                block.timestamp + DEADLINE_BUFFER
            );

            // Reset approvals after use
            WANT.forceApprove(address(ROUTER), 0);
            PAIRED_TOKEN.forceApprove(address(ROUTER), 0);
        }

        // Step 3: Stake LP tokens in rewards gauge
        uint256 lpBalance = LP_TOKEN.balanceOf(address(this));
        if (lpBalance > 0 && address(REWARDS_GAUGE) != address(0)) {
            // Just-in-time approval
            IERC20(address(LP_TOKEN)).forceApprove(address(REWARDS_GAUGE), lpBalance);
            REWARDS_GAUGE.deposit(lpBalance);
            IERC20(address(LP_TOKEN)).forceApprove(address(REWARDS_GAUGE), 0);
        }
    }

    /// @notice Withdraws liquidity
    /// @param amount Amount to withdraw (in want tokens)
    /// @return withdrawn Actual amount of want received from this withdrawal
    function _withdraw(uint256 amount) internal override returns (uint256 withdrawn) {
        if (amount == 0) return 0;

        // Record balance before to compute delta
        uint256 wantBefore = WANT.balanceOf(address(this));

        // Step 1: Calculate LP tokens needed
        uint256 totalWantInPool = _estimateWantInLp();
        if (totalWantInPool == 0) return 0;

        uint256 lpBalance    = balanceOfPool();
        uint256 lpToWithdraw = (lpBalance * amount) / totalWantInPool;
        if (lpToWithdraw > lpBalance) lpToWithdraw = lpBalance;

        // Step 2: Unstake from rewards gauge
        if (address(REWARDS_GAUGE) != address(0) && lpToWithdraw > 0) {
            REWARDS_GAUGE.withdraw(lpToWithdraw);
        }

        // Step 3: Remove liquidity with slippage protection
        if (lpToWithdraw > 0) {
            uint256 halfAmount = amount / 2;
            uint256 minWant    = halfAmount - (halfAmount * slippageBps) / BPS_DIVISOR;
            uint256 minPaired = 0; // paired will be swapped back

            // Just-in-time approval
            IERC20(address(LP_TOKEN)).forceApprove(address(ROUTER), lpToWithdraw);

            ROUTER.removeLiquidity(
                address(WANT),
                address(PAIRED_TOKEN),
                lpToWithdraw,
                minWant,
                minPaired,
                address(this),
                block.timestamp + DEADLINE_BUFFER
            );

            IERC20(address(LP_TOKEN)).forceApprove(address(ROUTER), 0);
        }

        // Step 4: Swap paired token back to want
        uint256 pairedBalance = PAIRED_TOKEN.balanceOf(address(this));
        if (pairedBalance > 0) {
            _swapPairedForWant(pairedBalance);
        }

        // Return only the delta (amount received in this call)
        withdrawn = WANT.balanceOf(address(this)) - wantBefore;
    }

    /// @notice Harvests rewards and compounds
    function _harvest() internal override returns (uint256 profit) {
        if (address(REWARDS_GAUGE) == address(0) || address(REWARD_TOKEN) == address(0)) {
            return 0;
        }

        uint256 wantBefore = WANT.balanceOf(address(this));

        // Claim rewards
        REWARDS_GAUGE.getReward(address(this));

        // Swap rewards to want
        uint256 rewardBalance = REWARD_TOKEN.balanceOf(address(this));
        if (rewardBalance > 0) {
            _swapRewardForWant(rewardBalance);
        }

        uint256 wantAfter = WANT.balanceOf(address(this));
        if (wantAfter > wantBefore) {
            profit = wantAfter - wantBefore;
            // Compound by re-depositing profit
            if (profit > 0) {
                _deposit(profit);
            }
        }
    }

    /// @notice Emergency withdraw all funds
    function _emergencyWithdraw() internal override {
        // Unstake from gauge
        if (address(REWARDS_GAUGE) != address(0)) {
            uint256 staked = REWARDS_GAUGE.balanceOf(address(this));
            if (staked > 0) {
                REWARDS_GAUGE.withdraw(staked);
            }
        }

        // Remove all liquidity — accept any output in emergency
        uint256 lpBalance = LP_TOKEN.balanceOf(address(this));
        if (lpBalance > 0) {
            IERC20(address(LP_TOKEN)).forceApprove(address(ROUTER), lpBalance);
            ROUTER.removeLiquidity(
                address(WANT),
                address(PAIRED_TOKEN),
                lpBalance,
                0,
                0,
                address(this),
                block.timestamp + DEADLINE_BUFFER
            );
            IERC20(address(LP_TOKEN)).forceApprove(address(ROUTER), 0);
        }

        // Swap all paired back to want
        uint256 pairedBalance = PAIRED_TOKEN.balanceOf(address(this));
        if (pairedBalance > 0) {
            _swapPairedForWant(pairedBalance);
        }
    }

    /*//////////////////////////////////////////////////////////////
                        INTERNAL HELPERS
    //////////////////////////////////////////////////////////////*/

    /// @notice Generic swap with slippage protection (just-in-time approval, reset after)
    /// @param tokenIn  Token to sell
    /// @param tokenOut Token to buy
    /// @param amount   Amount of tokenIn to sell
    function _swap(IERC20 tokenIn, IERC20 tokenOut, uint256 amount) internal {
        if (amount == 0) return;

        address[] memory path = new address[](2);
        path[0] = address(tokenIn);
        path[1] = address(tokenOut);

        uint256 minOut = _getMinOut(amount, path);

        tokenIn.forceApprove(address(ROUTER), amount);
        ROUTER.swapExactTokensForTokens(
            amount,
            minOut,
            path,
            address(this),
            block.timestamp + DEADLINE_BUFFER
        );
        tokenIn.forceApprove(address(ROUTER), 0);
    }

    function _swapWantForPaired(uint256 amount) internal { _swap(WANT, PAIRED_TOKEN, amount); }
    function _swapPairedForWant(uint256 amount) internal { _swap(PAIRED_TOKEN, WANT, amount); }
    function _swapRewardForWant(uint256 amount) internal { _swap(REWARD_TOKEN, WANT, amount); }

    /// @notice Calculates minimum output with slippage tolerance
    /// @param amountIn Input token amount
    /// @param path Swap path
    /// @return minOut Minimum output after slippage
    function _getMinOut(uint256 amountIn, address[] memory path) internal view returns (uint256 minOut) {
        try ROUTER.getAmountsOut(amountIn, path) returns (uint256[] memory amounts) {
            uint256 expectedOut = amounts[amounts.length - 1];
            minOut = expectedOut - (expectedOut * slippageBps) / BPS_DIVISOR;
        } catch {
            // If getAmountsOut fails (e.g., no liquidity), allow 0 minimum
            // This only happens in extreme edge cases
            minOut = 0;
        }
    }

    /// @notice Estimates total want value in LP position
    /// @dev Only counts the want-side of the LP, not paired side
    function _estimateWantInLp() internal view returns (uint256 total) {
        uint256 lpBalance = balanceOfPool();
        if (lpBalance == 0) return 0;

        uint256 lpTotalSupply = LP_TOKEN.totalSupply();
        if (lpTotalSupply == 0) return 0;

        (uint112 reserve0, uint112 reserve1,) = LP_TOKEN.getReserves();

        address token0 = LP_TOKEN.token0();
        uint256 wantReserve = (token0 == address(WANT)) ? uint256(reserve0) : uint256(reserve1);

        // Our share of the want-side reserve
        // Multiply by 2 to account for both sides (want + paired converted to want value)
        total = (wantReserve * lpBalance * 2) / lpTotalSupply;
    }

    /*//////////////////////////////////////////////////////////////
                            EVENTS
    //////////////////////////////////////////////////////////////*/

    event SlippageUpdated(uint256 newSlippage);
    event ApyUpdated(uint256 newApy);
    event RiskLevelUpdated(uint8 newRiskLevel);

    /*//////////////////////////////////////////////////////////////
                        ADMIN FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /// @notice Updates the slippage tolerance (max 10% = 1000 bps)
    function setSlippage(uint256 newSlippage) external onlyVault {
        if (newSlippage > 1000) revert InvalidSlippage();
        slippageBps = newSlippage;
        emit SlippageUpdated(newSlippage);
    }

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
