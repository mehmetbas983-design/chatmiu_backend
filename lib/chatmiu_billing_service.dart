import 'dart:async';
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:in_app_purchase/in_app_purchase.dart';

class ChatmiuBillingService {
  ChatmiuBillingService._internal();
  static final ChatmiuBillingService instance = ChatmiuBillingService._internal();

  final InAppPurchase _iap = InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _subscription;
  bool _available = false;
  List<ProductDetails> _products = [];

  static const Set<String> coinProductIds = {
    'coin_pack_75',
    'coin_pack_150',
    'coin_pack_225',
    'coin_pack_450',
    'coin_pack_800',
    'coin_pack_1600',
    'coin_pack_4200',
    'coin_pack_7500',
  };

  bool get isAvailable => _available;
  List<ProductDetails> get products => _products;

  static const _billingOrigin = 'https://chatmiu-play-billing.onrender.com';

  Future<Map<String, dynamic>> _billingRequest(
    String path, Map<String, String> payload,
  ) async {
    final token = await FirebaseAuth.instance.currentUser?.getIdToken();
    if (token == null) throw StateError('Billing requires a signed-in user');
    final response = await http.post(
      Uri.parse('$_billingOrigin$path'),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode(payload),
    ).timeout(const Duration(seconds: 45));
    if (response.statusCode != 200) {
      throw StateError('Billing request failed (${response.statusCode})');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<void> initialize() async {
    _available = await _iap.isAvailable();
    if (!_available) {
      debugPrint('Chatmiu Billing: Google Play Billing henüz kullanılamıyor.');
      return;
    }

    _subscription?.cancel();
    _subscription = _iap.purchaseStream.listen(
      _onPurchaseUpdated,
      onDone: () => _subscription?.cancel(),
      onError: (Object error) {
        debugPrint('Chatmiu Billing hatası: $error');
      },
    );

    await loadProducts();
  }

  Future<void> loadProducts() async {
    if (!_available) return;
    try {
      final ProductDetailsResponse response = await _iap.queryProductDetails(coinProductIds);
      if (response.error == null) {
        _products = response.productDetails;
      } else {
        debugPrint('Ürün çekme hatası: ${response.error?.message}');
      }
    } catch (e) {
      debugPrint('Google Play ürünleri sorgulanamadı: $e');
    }
  }

  Future<bool> buyProduct(ProductDetails product) async {
    if (!_available) return false;
    try {
      final result = await _billingRequest('/prepare', {'productId': product.id});
      final accountId = result['accountId'];
      if (accountId is! String || accountId.isEmpty) return false;
      return await _iap.buyConsumable(
        purchaseParam: PurchaseParam(
          productDetails: product,
          applicationUserName: accountId,
        ),
        autoConsume: false,
      );
    } catch (e) {
      debugPrint('Satın alma başlatılamadı: $e');
      return false;
    }
  }

  Future<void> _onPurchaseUpdated(List<PurchaseDetails> purchaseDetailsList) async {
    for (final purchaseDetails in purchaseDetailsList) {
      if (purchaseDetails.status == PurchaseStatus.pending) {
        // Purchase pending
      } else if (purchaseDetails.status == PurchaseStatus.error) {
        debugPrint('Satın alma hatası: ${purchaseDetails.error?.message}');
        if (purchaseDetails.pendingCompletePurchase) {
          await _iap.completePurchase(purchaseDetails);
        }
      } else if (purchaseDetails.status == PurchaseStatus.purchased ||
                 purchaseDetails.status == PurchaseStatus.restored) {
        final verified = await _deliverCoins(purchaseDetails);
        if (verified && purchaseDetails.pendingCompletePurchase) {
          await _iap.completePurchase(purchaseDetails);
        }
      }
    }
  }

  Future<bool> _deliverCoins(PurchaseDetails purchase) async {
    try {
      if (!coinProductIds.contains(purchase.productID)) return false;
      final token = purchase.verificationData.serverVerificationData;
      if (token.isEmpty) return false;
      final result = await _billingRequest('/redeem', {
        'productId': purchase.productID,
        'purchaseToken': token,
      });

      return result['coins'] != null;
    } catch (e) {
      debugPrint('Jeton yükleme sunucu onayı başarısız: $e');
      return false;
    }
  }

  void dispose() {
    _subscription?.cancel();
  }
}
