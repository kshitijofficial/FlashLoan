const { expect, assert } = require("chai");
const { ethers, network } = require("hardhat");
const { abi } = require("../artifacts/contracts/interfaces/IERC20.sol/IERC20.json");

describe("FlashLoan Contract", function () {
  let FLASHLOAN, BORROW_AMOUNT, FUND_AMOUNT, initialFundingHuman, txArbitrage;

  const DECIMALS = 18;

  // --- BSC mainnet addresses ---
  const BUSD_WHALE = "0xf977814e90da44bfa03b6295a0616a897441acec";
  const BUSD = "0xe9e7CEA3DedcA5984780Bafc599bD69ADd087D56";
  const CAKE = "0x0E09FaBB73Bd3Ade0a17ECC321fD13a19e81cE82";
  const CROX = "0x2c094F5A7D1146BB93850f629501eB749f6Ed491";

  const provider = ethers.provider;
  const busdInstance = new ethers.Contract(BUSD, abi, provider);

  beforeEach(async () => {
    // --- Impersonate the BUSD whale ---
    await network.provider.request({
      method: "hardhat_impersonateAccount",
      params: [BUSD_WHALE],
    });

    const whaleSigner = await ethers.getSigner(BUSD_WHALE);

    // --- Deploy FlashLoan contract ---
    const FlashLoan = await ethers.getContractFactory("FlashLoan");
    FLASHLOAN = await FlashLoan.deploy();
    await FLASHLOAN.deployed();

    // --- Define amounts ---
    const borrowAmountHuman = "1";
    BORROW_AMOUNT = ethers.utils.parseUnits(borrowAmountHuman, DECIMALS);
    initialFundingHuman = "30";
    FUND_AMOUNT = ethers.utils.parseUnits(initialFundingHuman, DECIMALS);

    // --- Transfer BUSD to FlashLoan contract ---
    const busdAsWhale = busdInstance.connect(whaleSigner);
    const whaleBalance = await busdAsWhale.balanceOf(BUSD_WHALE);
    console.log("Whale BUSD balance:", ethers.utils.formatUnits(whaleBalance, 18));

    expect(whaleBalance).to.be.gt(FUND_AMOUNT);

    const tx = await busdAsWhale.transfer(FLASHLOAN.address, FUND_AMOUNT);
    await tx.wait();

    const contractBalance = await busdInstance.balanceOf(FLASHLOAN.address);
    console.log("Funded contract BUSD balance:", ethers.utils.formatUnits(contractBalance, 18));

    expect(contractBalance).to.equal(FUND_AMOUNT);
  });

  describe("Arbitrage Execution", function () {
    it("ensures the contract is funded", async () => {
      const flashLoanBalance = await FLASHLOAN.getBalanceOfToken(BUSD);
      const flashLoanBalanceHuman = ethers.utils.formatUnits(flashLoanBalance, DECIMALS);
      expect(Number(flashLoanBalanceHuman)).to.equal(Number(initialFundingHuman));
    });

    it("executes the arbitrage if it's give error Not benifited arbitrage", async () => {
      txArbitrage = await FLASHLOAN.initateArbitrage(BUSD, BORROW_AMOUNT);
      assert(txArbitrage);

      // Print balances
      const contractBalanceBUSD = await FLASHLOAN.getBalanceOfToken(BUSD);
      const formattedBalBUSD = Number(ethers.utils.formatUnits(contractBalanceBUSD, DECIMALS));
      console.log("Balance of BUSD:", formattedBalBUSD);

      const contractBalanceCROX = await FLASHLOAN.getBalanceOfToken(CROX);
      const formattedBalCROX = Number(ethers.utils.formatUnits(contractBalanceCROX, DECIMALS));
      console.log("Balance of CROX:", formattedBalCROX);

      const contractBalanceCAKE = await FLASHLOAN.getBalanceOfToken(CAKE);
      const formattedBalCAKE = Number(ethers.utils.formatUnits(contractBalanceCAKE, DECIMALS));
      console.log("Balance of CAKE:", formattedBalCAKE);
    });
  });
});