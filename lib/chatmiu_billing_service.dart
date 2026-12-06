import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'chatmiu_match_service.dart';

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
    final PurchaseParam purchaseParam = PurchaseParam(productDetails: product);
    try {
      return await _iap.buyConsumable(purchaseParam: purchaseParam);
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
      final packageId = purchase.productID.replaceFirst('coin_pack_', '');
      final operation = purchase.purchaseID ?? purchase.transactionDate ?? 'play_purchase_${DateTime.now().millisecondsSinceEpoch}';

      final result = await MatchService.request('/test-purchase', {
        'packageId': packageId,
        'operation': operation.padRight(20, '0').substring(0, 20),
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
