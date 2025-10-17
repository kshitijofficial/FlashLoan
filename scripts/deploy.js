const { ethers } = require("hardhat");

async function main() {
  console.log("Deploying FlashLoan contract...");

  // Get the deployer's account
  const [deployer] = await ethers.getSigners();
  console.log("Deploying with account:", deployer.address);
  console.log("Account balance:", ethers.utils.formatEther(await deployer.getBalance()), "BNB");

  // Deploy FlashLoan contract
  const FlashLoan = await ethers.getContractFactory("FlashLoan");
  const flashLoan = await FlashLoan.deploy();
  await flashLoan.deployed();

  console.log("FlashLoan contract deployed to:", flashLoan.address);
  console.log("Contract owner:", await flashLoan.owner());

  
  // Verify deployment
  const contractBalance = await flashLoan.getBalanceOfToken("0xe9e7CEA3DedcA5984780Bafc599bD69ADd087D56");
  console.log("\n Contract BUSD Balance:", ethers.utils.formatEther(contractBalance));

 
}

main()
  .then(() => process.exit(0))
  .catch((error) => {
    console.error(" Deployment failed:");
    console.error(error);
    process.exit(1);
  });