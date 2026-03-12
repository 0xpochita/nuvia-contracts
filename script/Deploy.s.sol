// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.30;

import {Script, console} from "forge-std/Script.sol";
import {NuviaVault} from "../src/NuviaVault.sol";
import {LendingStrategy} from "../src/strategies/LendingStrategy.sol";
import {MockUSDC} from "../src/MockToken/MockUSDC.sol";
import {MockcbBTC} from "../src/MockToken/MockcbBTC.sol";
import {MockcbETH} from "../src/MockToken/MockcbETH.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/// @title Deploy Script for Nuvia Protocol
/// @notice Deploys all contracts to testnet
/// @dev Run with: forge script script/Deploy.s.sol:DeployScript --rpc-url $RPC_URL --broadcast --verify
contract DeployScript is Script {
    // Deployed contract addresses
    MockUSDC public mockUsdc;
    MockcbBTC public mockCbBtc;
    MockcbETH public mockCbEth;
    NuviaVault public vault;

    function run() external {
        // Load environment variables
        uint256 deployerPrivateKey = vm.envUint("DEPLOYER_PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        address feeCollector = vm.envOr("FEE_COLLECTOR_ADDRESS", deployer);
        address keeper = vm.envOr("KEEPER_ADDRESS", deployer);

        console.log("=== DEPLOYMENT CONFIGURATION ===");
        console.log("Deployer:", deployer);
        console.log("Fee Collector:", feeCollector);
        console.log("Keeper:", keeper);
        console.log("");

        vm.startBroadcast(deployerPrivateKey);

        // ============================================
        // STEP 1: Deploy Mock Tokens
        // ============================================
        console.log("=== DEPLOYING MOCK TOKENS ===");

        // Deploy MockUSDC
        mockUsdc = new MockUSDC();
        console.log("MockUSDC deployed at:", address(mockUsdc));

        // Deploy MockcbBTC
        mockCbBtc = new MockcbBTC();
        console.log("MockcbBTC deployed at:", address(mockCbBtc));

        // Deploy MockcbETH
        mockCbEth = new MockcbETH();
        console.log("MockcbETH deployed at:", address(mockCbEth));

        // ============================================
        // STEP 2: Deploy NuviaVault
        // ============================================
        console.log("");
        console.log("=== DEPLOYING NUVIA VAULT ===");

        vault = new NuviaVault(
            IERC20(address(mockUsdc)),
            "Nuvia USDC Vault",
            "nvUSDC",
            feeCollector
        );
        console.log("NuviaVault deployed at:", address(vault));

        // ============================================
        // STEP 3: Configure Mock Tokens
        // ============================================
        console.log("");
        console.log("=== CONFIGURING MOCK TOKENS ===");

        // Configure MockUSDC
        mockUsdc.setNuviaVault(address(vault));
        mockUsdc.setProtocol(address(vault));
        mockUsdc.setFeeReceiver(feeCollector);
        console.log("MockUSDC configured");

        // Configure MockcbBTC
        mockCbBtc.setNuviaVault(address(vault));
        mockCbBtc.setCoreContract(address(vault));
        mockCbBtc.setFeeTreasury(feeCollector);
        console.log("MockcbBTC configured");

        // Configure MockcbETH
        mockCbEth.setNuviaVault(address(vault));
        mockCbEth.setMainContract(address(vault));
        mockCbEth.setFeeManager(feeCollector);
        console.log("MockcbETH configured");

        // ============================================
        // STEP 4: Mint Initial Supply for Testing
        // ============================================
        console.log("");
        console.log("=== MINTING INITIAL SUPPLY ===");

        // Mint 1M USDC to deployer for testing
        mockUsdc.mint(deployer, 1_000_000 * 10 ** 6);
        console.log("Minted 1,000,000 USDC to deployer");

        // Mint 10 cbBTC to deployer for testing
        mockCbBtc.mint(deployer, 10 * 10 ** 8);
        console.log("Minted 10 cbBTC to deployer");

        // Mint 100 cbETH to deployer for testing
        mockCbEth.mint(deployer, 100 * 10 ** 18);
        console.log("Minted 100 cbETH to deployer");

        vm.stopBroadcast();

        // ============================================
        // DEPLOYMENT SUMMARY
        // ============================================
        console.log("");
        console.log("========================================");
        console.log("       DEPLOYMENT SUMMARY");
        console.log("========================================");
        console.log("");
        console.log("Network:", block.chainid);
        console.log("");
        console.log("Mock Tokens:");
        console.log("  MockUSDC:  ", address(mockUsdc));
        console.log("  MockcbBTC: ", address(mockCbBtc));
        console.log("  MockcbETH: ", address(mockCbEth));
        console.log("");
        console.log("Vault:");
        console.log("  NuviaVault:", address(vault));
        console.log("");
        console.log("Configuration:");
        console.log("  Owner:        ", deployer);
        console.log("  Fee Collector:", feeCollector);
        console.log("");
        console.log("========================================");
        console.log("");
        console.log("Next Steps:");
        console.log("1. Save these addresses to your .env file");
        console.log("2. Deploy strategies using DeployStrategy script");
        console.log("3. Add strategies to vault using addStrategy()");
        console.log("4. Test deposit/withdraw functionality");
        console.log("");
    }
}

/// @title Deploy Strategy Script
/// @notice Deploys a LendingStrategy and adds it to the vault
/// @dev Run with: forge script script/Deploy.s.sol:DeployLendingStrategyScript --rpc-url $RPC_URL --broadcast --verify
contract DeployLendingStrategyScript is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("DEPLOYER_PRIVATE_KEY");
        address vault = vm.envAddress("NUVIA_VAULT_ADDRESS");
        address usdc = vm.envAddress("MOCK_USDC_ADDRESS");
        address keeper = vm.envOr("KEEPER_ADDRESS", vm.addr(deployerPrivateKey));

        // For testnet, we use mock addresses
        // Replace with real protocol addresses on mainnet
        address lendingPool = vm.envOr("LENDING_POOL_ADDRESS", address(0x1));
        address rewardToken = vm.envOr("REWARD_TOKEN_ADDRESS", address(0x2));

        console.log("=== DEPLOYING LENDING STRATEGY ===");
        console.log("Vault:", vault);
        console.log("USDC:", usdc);
        console.log("Keeper:", keeper);

        vm.startBroadcast(deployerPrivateKey);

        // Deploy LendingStrategy
        LendingStrategy strategy = new LendingStrategy(
            vault,
            usdc,
            keeper,
            lendingPool,
            rewardToken,
            "Moonwell",  // Protocol name
            500,         // 5% APY
            1            // Medium risk
        );

        console.log("LendingStrategy deployed at:", address(strategy));

        // Add strategy to vault
        NuviaVault(vault).addStrategy(address(strategy));
        console.log("Strategy added to vault");

        vm.stopBroadcast();

        console.log("");
        console.log("=== STRATEGY DEPLOYMENT COMPLETE ===");
        console.log("Strategy Address:", address(strategy));
    }
}

/// @title Verify Deployment Script
/// @notice Verifies that all contracts are deployed and configured correctly
/// @dev Run with: forge script script/Deploy.s.sol:VerifyDeploymentScript --rpc-url $RPC_URL
contract VerifyDeploymentScript is Script {
    function run() external view {
        address vaultAddress = vm.envAddress("NUVIA_VAULT_ADDRESS");
        address usdcAddress = vm.envAddress("MOCK_USDC_ADDRESS");

        NuviaVault vault = NuviaVault(vaultAddress);
        MockUSDC usdc = MockUSDC(usdcAddress);

        console.log("=== VERIFICATION RESULTS ===");
        console.log("");

        // Vault Info
        console.log("Vault Information:");
        console.log("  Name:", vault.name());
        console.log("  Symbol:", vault.symbol());
        console.log("  Asset:", vault.asset());
        console.log("  Owner:", vault.owner());
        console.log("  Fee Collector:", vault.feeCollector());
        console.log("  Total Assets:", vault.totalAssets());
        console.log("  Total Supply:", vault.totalSupply());
        console.log("  Strategies Count:", vault.strategiesLength());
        console.log("  Performance Fee:", vault.performanceFee(), "bps");
        console.log("  Management Fee:", vault.managementFee(), "bps");
        console.log("  Paused:", vault.paused());
        console.log("");

        // USDC Info
        console.log("MockUSDC Information:");
        console.log("  Name:", usdc.name());
        console.log("  Symbol:", usdc.symbol());
        console.log("  Decimals:", usdc.decimals());
        console.log("  Total Supply:", usdc.totalSupply());
        console.log("  NuviaVault:", usdc.nuviaVault());
        console.log("");

        // Verification Checks
        console.log("Verification Checks:");

        bool vaultAssetCorrect = vault.asset() == address(usdc);
        console.log("  Vault asset is USDC:", vaultAssetCorrect ? "PASS" : "FAIL");

        bool usdcVaultSet = usdc.nuviaVault() == vaultAddress;
        console.log("  USDC nuviaVault set:", usdcVaultSet ? "PASS" : "FAIL");

        console.log("");
        console.log("=== VERIFICATION COMPLETE ===");
    }
}
