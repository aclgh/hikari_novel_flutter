import 'package:easy_refresh/easy_refresh.dart';
import 'package:get/get.dart';
import 'package:hikari_novel_flutter/models/page_state.dart';

import '../../models/recommend_block.dart';
import '../../models/resource.dart';
import '../../service/api_service.dart';
import '../../parser/parser.dart';

class RecommendController extends GetxController {
  final RxList<RecommendBlock> data = RxList();

  Rx<PageState> pageState = Rx(PageState.loading);
  String errorMsg = "";

  @override
  void onReady() {
    super.onReady();
    getRecommend();
  }

  Future<IndicatorResult> getRecommend() async {
    pageState.value = PageState.loading;

    final result = await ApiService.instance.getRecommend();
    switch (result) {
      case Success():
        try {
          final blocks = Parser.getRecommend(result.data);
          if (blocks.isEmpty) {
            errorMsg = "recommend_empty_error_tip".tr;
            pageState.value = PageState.error;
            return IndicatorResult.fail;
          }
          data.clear();
          data.addAll(blocks);
          pageState.value = PageState.success;
          return IndicatorResult.success;
        } catch (e) {
          errorMsg = e.toString();
          pageState.value = PageState.error;
          return IndicatorResult.fail;
        }
      case Error():
        errorMsg = result.error;
        pageState.value = PageState.error;
        return IndicatorResult.fail;
    }
  }
}
