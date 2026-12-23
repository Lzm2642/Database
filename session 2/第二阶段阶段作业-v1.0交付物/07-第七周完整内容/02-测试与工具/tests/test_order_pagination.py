from urllib.parse import parse_qs,urlsplit
from html import unescape
import re
import pytest
from app import db
from app.services import order_service as service


@pytest.mark.parametrize('status',[None,*service.ORDER_STATUSES])
def test_pages_cover_filtered_orders_once(status):
    expected=db.query_all('SELECT order_id FROM dbo.orders'+(' WHERE status=?' if status else '')+' ORDER BY order_id DESC',(status,) if status else ())
    first=service.get_orders_page(status)
    pages=[service.get_orders_page(status,p) for p in range(1,first['pagination']['pages']+1)]
    actual=[r['order_id'] for p in pages for r in p['orders']]
    assert actual==[r['order_id'] for r in expected]
    assert all(len(p['orders'])<=20 for p in pages)
    assert first['pagination']['total']==len(expected)
    assert service.get_orders_page(status,2147483647)==pages[-1]


def test_pagination_links_keep_filter_and_filter_form_resets_page(client,login):
    login('E002')
    status=db.query_one('SELECT TOP(1) status,COUNT(*) AS n FROM dbo.orders GROUP BY status ORDER BY COUNT(*) DESC')['status']
    html=client.get('/orders',query_string={'status':status}).get_data(as_text=True)
    assert '每页 20 条' in html
    links=re.findall(r'href="([^"]+)"[^>]*>下一页',html)
    assert links
    q=parse_qs(urlsplit(unescape(links[0])).query)
    assert q=={'status':[status],'page':['2']}
    second=client.get(unescape(links[0]))
    assert second.status_code==200 and '上一页' in second.get_data(as_text=True)
    form=re.search(r'<form class="filters".*?</form>',html,re.S).group()
    assert 'name="page"' not in form


@pytest.mark.parametrize('page',['0','-1','abc','1.5','2147483648'])
def test_invalid_page_rejected(client,login,page):
    login('E001')
    assert client.get('/orders',query_string={'page':page}).status_code==400
