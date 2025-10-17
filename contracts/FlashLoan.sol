// SPDX-License-Identifier: UNLICENSED
pragma solidity =0.6.6;

// Uniswap interface and library imports
import "./interfaces/IUniswapV2Factory.sol";
import "./interfaces/IUniswapV2Pair.sol";
import "./interfaces/IUniswapV2Router01.sol";
import "./interfaces/IUniswapV2Router02.sol";
import "./interfaces/IERC20.sol";
import "./libraries/UniswapV2Library.sol";
import "./libraries/SafeERC20.sol";

contract FlashLoan {
    using SafeERC20 for IERC20;
    
    // Factory and Routing Addresses
    address private constant PANCAKE_FACTORY = 0xcA143Ce32Fe78f1f7019d7d551a6402fC5350c73;
    address private constant PANCAKE_ROUTER = 0x10ED43C718714eb63d5aA57B78B54704E256024E;

    // Token Addresses
    address private constant BUSD = 0xe9e7CEA3DedcA5984780Bafc599bD69ADd087D56;
    address private constant WBNB = 0xbb4CdB9CBd36B01bD1cBaEBF2De08d9173bc095c;
    address private constant CROX = 0x2c094F5A7D1146BB93850f629501eB749f6Ed491;
    address private constant CAKE = 0x0E09FaBB73Bd3Ade0a17ECC321fD13a19e81cE82;

    uint256 private constant MAX_INT = 115792089237316195423570985008687907853269984665640564039457584007913129639935;
    
    address public owner;
    bool private locked; // Reentrancy guard
    
    // Modifiers
    modifier onlyOwner() {
        require(msg.sender == owner, "Not owner");
        _;
    }
    
    modifier noReentrancy() {
        require(!locked, "No reentrancy");
        locked = true;
        _;
        locked = false;
    }
    
    constructor() public {
        owner = msg.sender;
    }
    
    // Owner can withdraw stuck tokens
    function withdrawToken(address _token, uint256 _amount) external onlyOwner {
        IERC20(_token).safeTransfer(owner, _amount);
    }
    
    // Get contract balance
    function getBalanceOfToken(address _address) public view returns (uint256) {
        return IERC20(_address).balanceOf(address(this));
    }

    // Check profitability
    function checkResult(uint256 _repayAmount, uint256 _acquiredCoin) private pure returns(bool) {
        return _acquiredCoin > _repayAmount;
    }

    // Execute trade
    function placeTrade(
        address _fromToken,
        address _toToken,
        uint256 _amountIn
    ) private returns(uint256) {
        address pair = IUniswapV2Factory(PANCAKE_FACTORY).getPair(_fromToken, _toToken);
        require(pair != address(0), "Pool does not exist");

        // Calculate Amount Out
        address[] memory path = new address[](2);
        path[0] = _fromToken;
        path[1] = _toToken;

        uint256 amountRequired = IUniswapV2Router01(PANCAKE_ROUTER)
            .getAmountsOut(_amountIn, path)[1];

        // Add slippage protection (5% slippage tolerance)
        uint256 minAmountOut = (amountRequired * 95) / 100;
    
        uint256 amountReceived = IUniswapV2Router01(PANCAKE_ROUTER)
            .swapExactTokensForTokens(
                _amountIn, 
                minAmountOut, // Use slippage-protected amount
                path,
                address(this),
                block.timestamp + 300 // 5 minutes deadline
            )[1];

        require(amountReceived > 0, "Transaction Abort");
        
        return amountReceived;
    }

    // Initiate arbitrage
    function initiateArbitrage(address _busdBorrow, uint256 _amount) external noReentrancy {
        require(_busdBorrow == BUSD, "Only BUSD borrow supported");
        require(_amount > 0, "Amount must be greater than 0");
        
        // Approve tokens only if needed (gas optimization)
        if (IERC20(BUSD).allowance(address(this), PANCAKE_ROUTER) < _amount) {
            IERC20(BUSD).safeApprove(PANCAKE_ROUTER, 0); // Reset first
            IERC20(BUSD).safeApprove(PANCAKE_ROUTER, MAX_INT);
        }
        if (IERC20(CROX).allowance(address(this), PANCAKE_ROUTER) == 0) {
            IERC20(CROX).safeApprove(PANCAKE_ROUTER, MAX_INT);
        }
        if (IERC20(CAKE).allowance(address(this), PANCAKE_ROUTER) == 0) {
            IERC20(CAKE).safeApprove(PANCAKE_ROUTER, MAX_INT);
        }
         
        // Liquidity pool of BUSD and WBNB
        address pair = IUniswapV2Factory(PANCAKE_FACTORY).getPair(_busdBorrow, WBNB);
        require(pair != address(0), "Pool does not exist");
         
        address token0 = IUniswapV2Pair(pair).token0();
        address token1 = IUniswapV2Pair(pair).token1();

        uint256 amount0Out = _busdBorrow == token0 ? _amount : 0;
        uint256 amount1Out = _busdBorrow == token1 ? _amount : 0;
         
        bytes memory data = abi.encode(_busdBorrow, _amount, msg.sender);
        IUniswapV2Pair(pair).swap(amount0Out, amount1Out, address(this), data);
    }

    // Pancake callback
    function pancakeCall(
        address _sender,
        uint256 _amount0,
        uint256 _amount1,
        bytes calldata _data
    ) external {
        // Ensure this request came from the contract
        address token0 = IUniswapV2Pair(msg.sender).token0();
        address token1 = IUniswapV2Pair(msg.sender).token1();
        address pair = IUniswapV2Factory(PANCAKE_FACTORY).getPair(token0, token1);
        
        require(msg.sender == pair, "The sender needs to match the pair");
        require(_sender == address(this), "Sender should match the contract");

        // Decode data
        (address busdBorrow, uint256 amount, address myAddress) = abi.decode(
            _data,
            (address, uint256, address)
        );

        // Calculate repayment (0.3% fee)
        uint256 fee = ((amount * 3) / 997) + 1;
        uint256 repayAmount = amount + fee;

        // Assign loan amount
        uint256 loanAmount = _amount0 > 0 ? _amount0 : _amount1;

        // Execute arbitrage trades
        uint256 trade1Coin = placeTrade(BUSD, CROX, loanAmount);
        uint256 trade2Coin = placeTrade(CROX, CAKE, trade1Coin);
        uint256 trade3Coin = placeTrade(CAKE, BUSD, trade2Coin);

        // Check profitability
        bool profCheck = checkResult(repayAmount, trade3Coin);
        require(profCheck, "Arbitrage not profitable");

        // Calculate and transfer profit
        uint256 profit = trade3Coin - repayAmount;
        IERC20(BUSD).safeTransfer(myAddress, profit);

        // Repay flash loan
        IERC20(busdBorrow).safeTransfer(pair, repayAmount);
        
    }
}