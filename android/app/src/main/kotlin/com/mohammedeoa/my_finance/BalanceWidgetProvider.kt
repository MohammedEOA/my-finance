package com.mohammedeoa.my_finance

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/** Home-screen widget: current balance, this month's spending, and quick-add buttons. */
class BalanceWidgetProvider : HomeWidgetProvider() {
  override fun onUpdate(
      context: Context,
      appWidgetManager: AppWidgetManager,
      appWidgetIds: IntArray,
      widgetData: SharedPreferences,
  ) {
    appWidgetIds.forEach { widgetId ->
      val views = RemoteViews(context.packageName, R.layout.balance_widget).apply {
        setTextViewText(R.id.widget_space, widgetData.getString("space", null) ?: "مالي")
        setTextViewText(R.id.widget_balance, widgetData.getString("balance", null) ?: "افتح التطبيق")
        setTextViewText(R.id.widget_month, widgetData.getString("month", null) ?: "")
        setOnClickPendingIntent(
            R.id.widget_container,
            HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse("mali://home")))
        setOnClickPendingIntent(
            R.id.widget_add_expense,
            HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse("mali://add?kind=expense")))
        setOnClickPendingIntent(
            R.id.widget_add_income,
            HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse("mali://add?kind=income")))
      }
      appWidgetManager.updateAppWidget(widgetId, views)
    }
  }
}
